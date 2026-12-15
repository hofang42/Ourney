# Đo ảnh và thời gian mở trên Android

Bộ đo #475 dùng hai điện thoại vật lý cho cùng một bản ứng dụng, một máy phổ thông và một máy tầm trung. Mỗi máy thử camera của Ourney và nhập ảnh thư viện, ở cảnh đủ/thiếu sáng, trực tuyến/ngoại tuyến. Mỗi ô cần ít nhất 20 lượt hoàn thành. Ghi cả lần thất bại. Ảnh gốc từ thư viện là đối chứng về dung lượng và độ rõ. Bản thử dùng cấu hình camera và nén mặc định của bản đang đo.

## Chuẩn bị

Dùng Python 3.10 trở lên trên máy đo. Cài hai thư viện trong môi trường Python riêng. Chạy từ thư mục gốc repo.

~~~shell
python -m pip install -r scripts/photo_bench/requirements.txt
python scripts/photo_bench/photo_bench.py fixtures sample-475 --seed 475
~~~

Thư mục mới có bright.jpg, dim.jpg, answer-key.txt và mẫu trials.csv trống. JPEG có cạnh dài 2.400 px, bốn nhóm chữ nhỏ, dấu hướng, hai dấu màu và tọa độ EXIF giả (0°, 0°). Ảnh lưu xoay với Orientation 6, khi mở đúng sẽ thấy chữ TOP ở phía trên, hình đỏ ở góc trái dưới. Dùng cùng ảnh nguồn cho hai điện thoại. Có thể tạo thêm bộ với hạt giống khác, cân bằng thứ tự và giấu đáp án khi chấm khả năng đọc. Ghi hạt giống/lần chụp và điều kiện thử kèm tệp ghi hình.

- Dùng thiết bị và tài khoản QA chỉ có dữ liệu tổng hợp. Trực tuyến dùng backend thử riêng. Ngoại tuyến bật chế độ máy bay và xác nhận không còn Wi-Fi. Dùng hành trình riêng đã có trên máy. Giữ cùng phiên bản ứng dụng, khoảng cách máy–bảng, độ sáng màn hình, mức phóng, nhiệt độ và đường đi trong ứng dụng giữa các cấu hình đối chiếu.
- Camera: in/hiển thị cùng một bảng thử, chụp trong điều kiện sáng và thiếu sáng thực sự. Ghi khoảng cách, ánh sáng, đèn flash và cả chế độ chụp hệ thống của ảnh đối chứng. JPEG nền tối kiểm được tương phản, phép đo camera thiếu sáng vẫn cần ánh sáng môi trường thực. Chụp đối chứng bằng camera hệ thống vào thư viện.
- Nhập: dùng JPEG tổng hợp hoặc tệp đối chứng đã chụp trong chính điều kiện đó. Trong mỗi lần thử, mở cùng cảnh ở thư viện và mở bản ảnh đã lưu trong Ourney. Mỗi điện thoại có một bí danh riêng ở cột handset, ví dụ qa-a. Ghi model, phiên bản Android và phiên bản + build ứng dụng.
- Dùng thiết bị thử cho phép hiển thị dấu chạm trong bản ghi màn hình. Ghi cấu hình đó, bật trước toàn bộ loạt đo và khôi phục sau đó. Tắt thông báo cá nhân trước khi quay. Giữ cùng phương pháp quay trên hai máy. Việc quay màn hình có thể làm tăng thời gian đo được.

## Đo một lượt

1. Khởi động lại tiến trình Ourney trong tài khoản thử có sẵn. Dùng một lần đăng mới cho mỗi lượt. Chỉ một lượt cho mỗi video, tối đa 180 giây; đặt tên video riêng trong toàn bộ bảng. Có thể quay bằng trình ghi màn hình Android hoặc lệnh sau trên thiết bị đã chọn. Thay SERIAL và tên tệp trước khi chạy.

   ~~~shell
   adb -s SERIAL shell screenrecord --time-limit 90 /sdcard/Movies/qa475-a-001.mp4
   adb -s SERIAL pull /sdcard/Movies/qa475-a-001.mp4 .
   ~~~

2. Ghi bảy mốc dưới đây trong cùng video. Dùng khung đầu tiên có dấu chạm cho điểm bắt đầu, khung đầu tiên có nội dung ảnh ổn định cho điểm kết thúc. Bản ghi không thấy rõ mốc nào thì đánh dấu lượt thất bại và ghi lý do.

   | Mốc | Hành động quan sát được |
   | --- | --- |
   | capture | Bấm màn trập Ourney hoặc xác nhận tệp trong bộ chọn ảnh |
   | preview | Màn soạn hiện đúng bảng thử |
   | post | Bấm đăng một lần |
   | first_open | Bấm mở ảnh vừa đăng từ hành trình lần đầu |
   | first_full | Trình xem hiển thị ảnh đầy đủ, đã hết lớp ảnh nhỏ/tải |
   | cached_open | Quay lại hành trình rồi bấm mở lại đúng ảnh |
   | cached_full | Trình xem hiển thị lại ảnh đầy đủ |

   Khung bấm đăng phải sau khung hiện preview, khung mở lần đầu phải sau khung bấm đăng và khung mở lại phải sau khung hiện ảnh đầy đủ lần đầu. Mỗi cặp này cũng cần thời điểm trình chiếu tăng. Nếu lần chạm và kết quả của chính nó xuất hiện cùng khung, dùng cùng mốc cho capture/preview, first_open/first_full hoặc cached_open/cached_full.

   Giữ cùng nhịp chuyển từ đăng đến lần mở thứ nhất. Thời gian post → first_full bao gồm cả thao tác điều hướng của người đo; báo riêng first_open → first_full. Lần mở thứ nhất dùng ID ảnh mới chưa từng vào trình xem. Ứng dụng có thể đã ghi tệp vào bộ nhớ cục bộ lúc đăng. Lần mở thứ hai dùng cùng ID trong cùng tiến trình. Thời gian của bộ chọn tệp và thời gian từ bấm màn trập có ý nghĩa khác nhau, bảng tổng hợp giữ chúng ở hai nhóm riêng.

3. Tìm khung bằng bảng ảnh. Tăng start để đi tới đoạn sau, dùng bước lớn để tìm vùng trước, sau đó dùng bước 1 ở ranh giới. Thay bảy chỉ số ví dụ bằng khung thực sự quan sát; công cụ lấy thời điểm trình chiếu của từng khung trong video, kể cả khi FPS thay đổi.

   ~~~shell
   python scripts/photo_bench/video_marks.py sheet qa475-a-001.mp4 overview.png --start 0 --step 15 --count 40
   python scripts/photo_bench/video_marks.py sheet qa475-a-001.mp4 detail.png --start 20 --step 1 --count 15
   python scripts/photo_bench/video_marks.py markers qa475-a-001.mp4 30 48 85 116 130 181 189
   ~~~

4. Trong khoảng giữa preview và post, có thể lưu bản sao tệp đầu vào của riêng lượt QA trước khi ứng dụng dọn bản tạm. Sau khi đăng, lấy đúng tệp ảnh đầy đủ và ảnh nhỏ tương ứng với ID vừa mở trong bộ nhớ hoặc backend thử nghiệm. Dùng tệp gốc của chính lượt chụp/nhập để lấy original_bytes. Kiểm kích thước, hướng và sự có mặt của IFD GPS ở JPEG bằng lệnh dưới. Nếu không đọc được tệp hoặc không phân biệt được bản đầy đủ, ghi rõ bước thiếu. Chỉ thu ảnh tổng hợp.

   ~~~shell
   python scripts/photo_bench/photo_bench.py inspect original.jpg posted.jpg thumbnail.jpg
   ~~~

5. Cho người chấm đọc bốn cụm chữ từ bản gốc và ảnh đầy đủ, ở cùng kích thước hiển thị trên cùng điện thoại. Ghi số ký tự đúng theo vị trí (0–16 mỗi ảnh), đối chiếu đáp án sau khi đọc. Không chấm từ hình thu nhỏ hoặc video nén. Ghi upright=yes khi hướng dấu trên và góc màu đúng. Ghi gps_absent=yes khi ảnh đăng và ảnh nhỏ không còn IFD EXIF GPS. Dùng ảnh nhập có GPS giả làm đối chứng để biết bộ đo phân biệt được đầu vào có GPS; với camera, ghi riêng nếu nguồn vốn đã thiếu GPS. Số byte của hai JPEG là dung lượng tệp, chi phí truyền thực tế cần phép đo mạng riêng.

6. Điền một dòng cho từng lượt trong trials.csv. environment nhận physical, emulator hoặc synthetic; device_class nhận entry/mid; source nhận camera/import; light nhận bright/dim; network nhận online/offline. Với status=ok ghi đủ bảy thời điểm, các số byte, số ký tự đúng và hai cột kiểm tra. Với status=failed ghi reason, giữ trial, điều kiện và clip nếu có; có thể bỏ trống các số đo còn thiếu. Chỉ số trial tăng trong từng cấu hình. Khi chạy lại sau lỗi, thêm dòng mới.

~~~shell
python scripts/photo_bench/photo_bench.py summarize sample-475/trials.csv
python -m unittest discover -s scripts/photo_bench -v
~~~

Công cụ kiểm tra trùng đường dẫn video trên toàn bộ bảng trước khi đếm lượt. Các cách viết `clips/a.mp4`, `./clips/a.mp4` và `CLIPS\A.MP4` cùng chỉ một bản ghi.

Báo cáo tính trung vị và p95 theo hạng gần nhất, tách thời gian, dung lượng, tỷ lệ đọc đúng và các lượt sai hướng/còn GPS. Bảng ghi riêng lỗi và ô còn thiếu. Mức đủ mẫu thực tính theo bản ứng dụng, loại máy, thiết bị và điều kiện; kết quả từ máy giả lập hoặc dữ liệu tổng hợp chỉ dùng để kiểm bộ đo. Quyết định đổi cấu hình nén cần đối chiếu cả chất lượng, độ trễ, dung lượng và các kiểm tra ảnh trên thiết bị thật.
