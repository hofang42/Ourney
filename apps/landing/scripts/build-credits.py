"""Generate bilingual photo credits from the audited home asset inventory."""
import argparse
import html
import json
import re
from collections import defaultdict
from pathlib import Path
from PIL import Image

LANDING = Path(__file__).resolve().parents[1]

def esc(value):
    return html.escape(str(value), quote=True)

def slug(value):
    return re.sub(r'[^a-zA-Z0-9]+', '-', value).strip('-')

def merge_loops(inventory):
    """Merge the renderer's audited sources by original photo URL."""
    by_url = {photo['source_url'].rstrip('/'): photo for photo in inventory['photos']}
    loop_sources = defaultdict(list)
    group = None
    for line in (LANDING.parents[1] / 'scripts/landing-loop-sources.md').read_text(encoding='utf-8').splitlines():
        if line.startswith('## '):
            group = line[3:].split(' ')[0]
        if not line.startswith('| ') or '.jpg |' not in line:
            continue
        cells = [cell.strip() for cell in line.strip('|').split('|')]
        filename = cells[0]
        if group == 'hoa-don':
            _, _, title, author, url, license_name = cells
            loops = [1, 2, 5]
        else:
            _, title, author, url, license_name = cells
            loops = [3] if group == 'photocopy' else [4]
        source = group + '/' + filename
        # Renderer roles are usage notes, not original photo titles.
        title = {
            'L6-ho.jpg': 'Hoan Kiem Lake',
            'L2-pho.jpg': 'Pho, Un jour à Hà Nội, Montparnasse, Paris 22 December 2016 002',
            'L3-ca-phe-trung.jpg': 'Cà phê trứng Giảng 1 (cơ sở 1 tại Nguyễn Hữu Huân)',
        }.get(filename, title)
        photo = by_url.get(url.rstrip('/'))
        if photo is None:
            photo = dict(source=source, assets=[], title=title.strip('"'), author=author,
                         source_url=url, license=license_name,
                         license_url=('https://creativecommons.org/licenses/by/2.0/' if license_name == 'CC BY 2.0'
                                      else 'https://creativecommons.org/publicdomain/zero/1.0/' if license_name == 'CC0 1.0'
                                      else 'https://creativecommons.org/publicdomain/mark/1.0/'),
                         edits='Cropped and color graded for the app-screen loops.')
            inventory['photos'].append(photo)
            by_url[url.rstrip('/')] = photo
        if filename == 'L2-pho.jpg':
            photo['location_note'] = {
                'vi': 'Ảnh phở được chụp tại Paris. Nhóm “Sáng thứ Bảy” không ghi địa danh.',
                'en': 'The phở photo was taken in Paris. The “Saturday morning” group names no city.'}
        for n in loops:
            loop_sources[n].append(photo['source'])
            for extension in ['webm', 'mp4', '-poster.webp']:
                asset = f'assets/loops/loop-{n}.v2' + (extension if extension.startswith('-') else '.' + extension)
                if asset not in photo['assets']:
                    photo['assets'].append(asset)
    for n, sources in loop_sources.items():
        for suffix in ['.webm', '.mp4', '-poster.webp']:
            inventory['outputs'].append(dict(asset=f'assets/loops/loop-{n}.v2{suffix}', photos=sources))

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--photo-root', type=Path, default=Path('E:/Ourney/CapCutVideo/ad-motion/photos'))
    args = parser.parse_args()
    inventory = json.loads((LANDING / 'assets/screens-v3/used-photos.json').read_text(encoding='utf-8'))
    merge_loops(inventory)
    # p13 #squad: interactive wall reuses the loop-4 source photographs.
    squad_thumbnails = {
        'xa-ma-gan/L6-ho.jpg': 'assets/real/squad-lake.webp',
        'xa-ma-gan/L2-pho.jpg': 'assets/real/squad-pho.webp',
        'xa-ma-gan/L3-ca-phe-trung.jpg': 'assets/real/squad-egg-coffee.webp',
    }
    for source, asset in squad_thumbnails.items():
        inventory['outputs'].append(dict(asset=asset, photos=[source]))
    photos = inventory['photos']
    by_source = {photo['source']: photo for photo in photos}
    for output in inventory['outputs']:
        for source in output['photos']:
            if source not in by_source:
                raise ValueError(f'Missing photo attribution for {source} in {output["asset"]}')
            assets = by_source[source]['assets']
            if output['asset'] not in assets:
                assets.append(output['asset'])
    grouped = defaultdict(list)
    thumbnails = LANDING / 'assets/credits'
    thumbnails.mkdir(exist_ok=True)
    for photo in photos:
        photo['id'] = slug(photo['source'])
        if any(asset in photo['assets'] for asset in ['assets/real/hero-travel.webp', 'assets/real/travel.webp']):
            photo['assets'] = list(dict.fromkeys(photo['assets'] + ['assets/og/og-home-v3.png', 'assets/og/og-home-v3-en.png']))
        image = Image.open(args.photo_root / photo['source']).convert('RGB')
        image.thumbnail((240, 180))
        image.save(thumbnails / (photo['id'] + '.webp'), 'WEBP', quality=70, method=6)
        photo['thumbnail'] = '/assets/credits/' + photo['id'] + '.webp'
        photo['thumbnail_width'], photo['thumbnail_height'] = image.size
        grouped[photo['source'].split('/')[0]].append(photo)
    keep = {photo['id'] + '.webp' for photo in photos}
    for old in thumbnails.glob('*.webp'):
        if old.name not in keep:
            assert old.resolve().parent == thumbnails.resolve()
            old.unlink()
    (thumbnails / 'index.json').write_text(json.dumps(photos, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    template = (LANDING / 'privacy.html').read_text(encoding='utf-8')
    head = template.split('<body', 1)[0]
    head = head.replace('ourney · chính sách riêng tư', 'ourney · nguồn ảnh và giấy phép')
    head = head.replace('Ourney lưu dữ liệu gì, ai xem được và cách xóa tài khoản cùng dữ liệu của bạn.', 'Nguồn ảnh, tác giả và giấy phép của các ảnh trên trang chủ Ourney, kể cả ảnh trong màn hình app.')
    head = head.replace('href="https://ourney.tech/privacy"', 'href="https://ourney.tech/credits"')
    head = head.replace('</head>', '  <link rel="stylesheet" href="/credits.css">\n</head>')
    header = re.search(r'  <header class="nav doc-nav">.*?</header>', template, re.S)[0].replace(' aria-current="page"', '')
    header = header.replace('</nav>', '<a href="/credits" data-doc-link data-i18n="doc_credits_link" aria-current="page">nguồn ảnh</a></nav>', 1)
    header = header.replace('data-i18n-aria="nav_lang_aria"', 'data-i18n-aria="credits_lang_aria"')
    footer = re.search(r'  <footer class="footer">.*?</footer>', template, re.S)[0].replace(' aria-current="page"', '')
    footer = footer.replace('</ul>', '<li><a href="/credits" data-doc-link data-i18n="doc_credits_link" aria-current="page">nguồn ảnh</a></li></ul>')
    labels = {
        'vi': {'title': 'nguồn ảnh và giấy phép.', 'lede': 'Các ảnh dưới đây xuất hiện trên trang chủ, kể cả bên trong màn hình app. Ảnh được cắt, thu nhỏ hoặc chỉnh màu như ghi chú.', 'toc': 'Trong trang này', 'author': 'Tác giả', 'source': 'Ảnh gốc', 'license': 'Giấy phép', 'used': 'Dùng trong', 'edits': 'Chỉnh sửa', 'assets': 'Ảnh trên trang chủ', 'interface': 'Giao diện, logo và phông chữ', 'photo_note': 'Tên ảnh và tên tác giả được giữ theo nguồn gốc. / Original photo titles and author names.', 'blank': 'Giao diện Ourney, không chứa ảnh bên thứ ba.', 'brand_note': 'Giao diện, logo và icon: dự án Ourney. Liên kết dưới đây dẫn tới các tệp gốc trong dự án.', 'font_note': 'Các phông chữ sử dụng SIL Open Font License.', 'og_note': 'Hai ảnh xem trước khi chia sẻ trang chủ được chụp từ phần mở đầu, dùng cùng ảnh món ăn Sài Gòn và logo được liệt kê ở đây.'},
        'en': {'title': 'photo credits.', 'lede': 'These photos appear on the home page, including in the app screens. Cropping, resizing and color adjustments are noted below.', 'toc': 'On this page', 'author': 'Author', 'source': 'Original photo', 'license': 'Licence', 'used': 'Used in', 'edits': 'Edits', 'assets': 'Home image files', 'interface': 'Interface, logos and fonts', 'photo_note': 'Original photo titles and author names.', 'blank': 'Ourney interface, without third-party photographs.', 'brand_note': 'Interface, logos and icons: the Ourney project. The links below lead to the original project files.', 'font_note': 'The fonts use the SIL Open Font License.', 'og_note': 'Both home social-preview images are captured from the hero, using the same Saigon food photos and logos credited here.'},
    }
    group_labels = {'hoa-don': ('Sách và học tập', 'Books and study'), 'bakery': ('Ảnh trong hành trình cặp đôi', 'Photos in the couple journey'), 'nhom-chat': ('Chạy và vận động', 'Running and exercise'), 'photocopy': ('Món ăn Sài Gòn', 'Saigon food'), 'xa-ma-gan': ('Ảnh trong nhóm Sáng thứ Bảy', 'Saturday morning group photos')}
    sections = []
    for lang, text in labels.items():
        toc = ''.join(f'<li><a href="#{lang}-{group}">{esc(group_labels[group][lang == "en"])}</a></li>' for group in group_labels)
        toc += f'<li><a href="#{lang}-assets">{text["assets"]}</a></li><li><a href="#{lang}-interface">{text["interface"]}</a></li>'
        body = []
        for group, names in group_labels.items():
            cards = []
            for photo in grouped[group]:
                original_edits = photo.get('edits', '')
                if lang == 'vi':
                    edits = 'Ảnh được cắt theo khung và thu nhỏ.'
                    if 'warm grade' in original_edits or group in ('hoa-don', 'nhom-chat', 'photocopy', 'xa-ma-gan'):
                        edits += ' Bản ảnh chuẩn bị có chỉnh màu ấm.'
                    if photo['source'] == 'bakery/03.jpg':
                        edits += ' Đã cắt 1.300 px phía trên để bỏ một phần nhãn thiết bị.'
                    if photo['source'] == 'hoa-don/p08-den-dau.jpg':
                        edits += ' Bản ảnh chuẩn bị làm mờ nhẹ 1,2 px để chữ trên trang sách không đọc được.'
                else:
                    edits = original_edits + ' Credit thumbnail resized to fit 240 × 180 pixels.'
                if photo.get('location_note'):
                    edits += ' ' + photo['location_note'][lang]
                assets = ', '.join(f'<a href="/{esc(asset)}"><code>{esc(Path(asset).name)}</code></a>' for asset in photo['assets'])
                cards.append(f'''<article class="credit-photo" id="{lang}-{photo['id']}"><img src="{photo['thumbnail']}" width="{photo['thumbnail_width']}" height="{photo['thumbnail_height']}" loading="lazy" decoding="async" alt=""><div><h3>{esc(photo['title'])}</h3><p><b>{text['author']}:</b> {esc(photo['author'])}</p><p><a href="{esc(photo['source_url'])}">{text['source']}</a> · <a href="{esc(photo['license_url'])}">{esc(photo['license'])}</a></p><p>{text['edits']}: {esc(edits)}</p><details><summary>{text['used']}</summary><p class="credit-paths">{assets}</p></details></div></article>''')
            body.append(f'<section class="doc-section" id="{lang}-{group}"><h2>{esc(names[lang == "en"])}</h2>{"".join(cards)}</section>')
        output_rows = []
        for output in inventory['outputs']:
            refs = ', '.join(f'<a href="#{lang}-{slug(source)}">{esc(source)}</a>' for source in output['photos']) or text['blank']
            output_rows.append(f'<li><a href="/{esc(output["asset"])}"><code>{esc(output["asset"])}</code></a><p>{refs}</p></li>')
        body.append(f'<section class="doc-section" id="{lang}-assets"><h2>{text["assets"]}</h2><p>{text["og_note"]}</p><p><a href="/assets/og/og-home-v3.png">OG · VI</a> · <a href="/assets/og/og-home-v3-en.png">OG · EN</a></p><ul class="credit-output-list">{"".join(output_rows)}</ul></section>')
        body.append(f'''<section class="doc-section" id="{lang}-interface"><h2>{text['interface']}</h2><p>{text['brand_note']}</p><p><a href="/assets/brand/wordmark.svg">Ourney wordmark</a> · <a href="/assets/brand/wordmark-compact.svg">Ourney compact wordmark</a> · <a href="/assets/brand/favicon.svg">Ourney favicon</a></p><p><a href="/support">{'Quyền tái sử dụng: liên hệ hỗ trợ.' if lang == 'vi' else 'For reuse permission, contact support.'}</a></p><p>{text['font_note']}</p><p><a href="/assets/fonts/OFL-BeVietnamPro.txt">Be Vietnam Pro · OFL</a> · <a href="/assets/fonts/OFL-spacegrotesk.txt">Space Grotesk · OFL</a></p></section>''')
        sections.append(f'''<article class="doc-grid" lang="{lang}" data-lang-block="{lang}"><header class="doc-head"><p class="eyebrow">Ourney · photo credits</p><h1>{text['title']}</h1><p class="lede">{text['lede']}</p><p class="doc-meta">{text['photo_note']}</p></header><aside class="doc-aside"><nav class="card doc-toc" aria-label="{text['toc']}"><p class="doc-toc-title">{text['toc']}</p><ol>{toc}</ol></nav></aside><div class="doc-main">{''.join(body)}</div></article>''')
    page = head + '<body data-doc="credits">\n  <a class="skip" href="#main" data-i18n="skip">Bỏ qua tới nội dung chính</a>\n' + header + '\n<main id="main" class="doc-stage"><div class="wrap doc-wrap">' + '\n'.join(sections) + '</div></main>\n' + footer + '\n<script src="/main.js" defer></script>\n</body></html>\n'
    (LANDING / 'credits.html').write_text(page, encoding='utf-8')
    print(f'Generated credits: {len(photos)} source photos, {len(inventory["outputs"])} derived assets, VI and EN.')

if __name__ == '__main__':
    main()
