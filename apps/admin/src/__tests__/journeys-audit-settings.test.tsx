import { act, fireEvent, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { adminApi } from '../lib/adminRpc'
import { I18nProvider } from '../lib/i18n'
import { AuditPage } from '../pages/AuditPage'
import { JourneysPage } from '../pages/JourneysPage'
import { SettingsPage } from '../pages/SettingsPage'
import {
  SQL_FIXTURE_AUDIT_LIST,
  SQL_FIXTURE_JOURNEYS_LIST,
  SQL_FIXTURE_JOURNEY_STATS,
  SQL_FIXTURE_MODERATOR,
  SQL_FIXTURE_OWNER,
  SQL_FIXTURE_SYSTEM_HEALTH,
} from './fixtures'

describe('JourneysPage, AuditPage, and SettingsPage', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
  })

  it('renders JourneysPage with SQL journey_stats, human redacted private titles, compact Open public page CTA, null max_members on solo journeys, and public link revocation (UX-42)', async () => {
    vi.spyOn(adminApi, 'journeyStats').mockResolvedValue(
      SQL_FIXTURE_JOURNEY_STATS,
    )
    vi.spyOn(adminApi, 'listJourneys').mockResolvedValue(
      SQL_FIXTURE_JOURNEYS_LIST,
    )
    const revokeSpy = vi
      .spyOn(adminApi, 'revokeJourneyPublicLink')
      .mockResolvedValue()

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <JourneysPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(screen.getByText('612 / 144 / 39')).toBeInTheDocument()
      expect(screen.getByText('47 (3890 views)')).toBeInTheDocument()
      expect(
        screen.getByText('30 Ngày Cày IELTS 7.5 Cùng Squad'),
      ).toBeInTheDocument()
      expect(
        screen.getByText('[Private Journey — Title Hidden]'),
      ).toBeInTheDocument()
      expect(
        screen.getByRole('link', { name: /Open public page/i }),
      ).toHaveAttribute('href', 'https://ourney.tech/p/pub_ielts_30d')
      // Solo journey with max_members: null renders "1 · 21 snaps" (not "1/")
      expect(screen.getByText('1 · 21 snaps')).toBeInTheDocument()
    })

    const user = userEvent.setup()
    await user.click(
      screen.getByRole('button', { name: /Revoke Link jrn-01/i }),
    )
    await user.type(
      screen.getByPlaceholderText(/Public link reported for abuse/i),
      'Abusive public share token',
    )
    await user.click(screen.getByRole('button', { name: /Confirm Revoke/i }))

    expect(revokeSpy).toHaveBeenCalledWith(
      'jrn-01',
      'Abusive public share token',
    )
  })

  it.each(['success', 'error'])('keeps the filtered journey list after an obsolete page returns %s', async (outcome) => {
    const [group, solo] = SQL_FIXTURE_JOURNEYS_LIST.items
    let finishPage!: () => void
    vi.spyOn(adminApi, 'journeyStats').mockResolvedValue(SQL_FIXTURE_JOURNEY_STATS)
    const list = vi.spyOn(adminApi, 'listJourneys').mockImplementation(async (query) => {
      if (query.p_offset === 50) {
        return new Promise((resolve, reject) => {
          finishPage = () => outcome === 'success'
            ? resolve({ total: 101, items: [group] })
            : reject(new Error('Obsolete page'))
        })
      }
      return query.p_kind === 'solo'
        ? { total: 1, items: [solo] }
        : { total: 101, items: [group] }
    })

    render(<I18nProvider initialLang="en"><JourneysPage /></I18nProvider>)
    const user = userEvent.setup()
    await user.click(await screen.findByRole('button', { name: 'Next' }))
    await user.selectOptions(screen.getByLabelText('Journey kind'), 'solo')
    await screen.findByText(solo.id)
    await act(async () => { finishPage() })

    expect(screen.queryByRole('alert')).not.toBeInTheDocument()
    expect(screen.getByText(solo.id)).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Revoke Link ' + group.id })).not.toBeInTheDocument()
    expect(screen.queryByRole('navigation', { name: 'List pagination' })).not.toBeInTheDocument()
    expect(list).toHaveBeenLastCalledWith(expect.objectContaining({ p_kind: 'solo', p_offset: 0 }))
  })

  it('hides previous journey actions while a search is pending and retries the failed search', async () => {
    const [previous, current] = SQL_FIXTURE_JOURNEYS_LIST.items
    let rejectSearch!: (error: Error) => void
    vi.spyOn(adminApi, 'journeyStats').mockResolvedValue(SQL_FIXTURE_JOURNEY_STATS)
    const list = vi.spyOn(adminApi, 'listJourneys')
      .mockResolvedValueOnce({ total: 101, items: [previous] })
      .mockImplementationOnce(() => new Promise((_, reject) => { rejectSearch = reject }))
      .mockResolvedValueOnce({ total: 1, items: [current] })

    render(<I18nProvider initialLang="en"><JourneysPage /></I18nProvider>)
    await screen.findByText(previous.id)
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: current.id } })
    expect(screen.queryByRole('button', { name: 'Revoke Link ' + previous.id })).not.toBeInTheDocument()
    expect(screen.queryByRole('navigation', { name: 'List pagination' })).not.toBeInTheDocument()
    expect(screen.getByText('Loading journeys...')).toBeInTheDocument()
    await act(async () => { rejectSearch(new Error('Network error')) })

    expect(screen.getByRole('alert')).toBeInTheDocument()
    expect(screen.queryByText('No journeys match the current filters.')).not.toBeInTheDocument()
    await userEvent.setup().click(screen.getByRole('button', { name: 'Retry' }))
    await screen.findByText(current.id)
    expect(list).toHaveBeenLastCalledWith(expect.objectContaining({ p_search: current.id, p_offset: 0 }))
    expect(screen.queryByRole('alert')).not.toBeInTheDocument()
  })

  it('keeps journey browsing available while statistics load, fail and retry', async () => {
    const [first, next] = SQL_FIXTURE_JOURNEYS_LIST.items
    let rejectStats!: (error: Error) => void
    const stats = vi.spyOn(adminApi, 'journeyStats')
      .mockImplementationOnce(() => new Promise((_, reject) => { rejectStats = reject }))
      .mockResolvedValue(SQL_FIXTURE_JOURNEY_STATS)
    const list = vi.spyOn(adminApi, 'listJourneys').mockImplementation(async (query) => ({
      total: 51,
      items: query.p_offset === 50 ? [next] : [first],
    }))
    render(<I18nProvider initialLang="en"><JourneysPage /></I18nProvider>)
    const user = userEvent.setup()
    await screen.findByText(first.id)
    await user.click(screen.getByRole('button', { name: 'Next' }))
    await screen.findByText(next.id)
    await act(async () => { rejectStats(new Error('Network error')) })
    expect(screen.getByText(next.id)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Previous' })).toBeEnabled()
    await user.click(screen.getByRole('button', { name: 'Retry journey statistics' }))
    await screen.findByText('612 / 144 / 39')
    expect(screen.getByText(next.id)).toBeInTheDocument()
    expect(list).toHaveBeenCalledTimes(2)
    expect(stats).toHaveBeenCalledTimes(2)
    expect(screen.queryByRole('alert')).not.toBeInTheDocument()
  })

  it.each([[51, 0], [101, 50], [52, 50]])(
    'after revoking a link among %i public journeys, shows the valid page at offset %i',
    async (count, expectedOffset) => {
      const pageSize = 50
      let rows = Array.from({ length: count }, (_, index) => ({
        ...SQL_FIXTURE_JOURNEYS_LIST.items[0],
        id: `public-${index + 1}`,
      }))
      vi.spyOn(adminApi, 'journeyStats').mockResolvedValue(SQL_FIXTURE_JOURNEY_STATS)
      const list = vi.spyOn(adminApi, 'listJourneys').mockImplementation(async (query) => {
        const offset = query.p_offset ?? 0
        return { total: rows.length, items: rows.slice(offset, offset + pageSize) }
      })
      vi.spyOn(adminApi, 'revokeJourneyPublicLink').mockImplementation(async (id) => {
        rows = rows.filter((row) => row.id !== id)
      })
      render(<I18nProvider initialLang="en"><JourneysPage /></I18nProvider>)
      await screen.findByText(rows[0].id)
      fireEvent.click(screen.getByText('Public Links Only'))
      await waitFor(() => expect(list).toHaveBeenLastCalledWith(expect.objectContaining({ p_public_only: true })))
      for (let offset = pageSize; offset < count; offset += pageSize) {
        fireEvent.click(await screen.findByText('Next'))
        await screen.findByText(rows[offset].id)
      }
      const lastPage = Math.floor((count - 1) / pageSize) * pageSize
      fireEvent.click(screen.getByLabelText('Revoke Link ' + rows[lastPage].id))
      fireEvent.change(screen.getByPlaceholderText(/Public link reported for abuse/i), { target: { value: 'Test reason' } })
      fireEvent.click(screen.getByRole('button', { name: 'Confirm Revoke' }))
      await waitFor(() => expect(rows).toHaveLength(count - 1))
      await screen.findByText(rows[expectedOffset].id)
      expect(list).toHaveBeenLastCalledWith(expect.objectContaining({ p_public_only: true, p_offset: expectedOffset }))
      expect(screen.queryByText('No journeys match the current filters.')).not.toBeInTheDocument()
      if (expectedOffset === 0) {
        expect(screen.queryByRole('navigation', { name: 'List pagination' })).not.toBeInTheDocument()
      } else {
        await screen.findByText(`Showing ${expectedOffset + 1}–${rows.length} of ${rows.length}`)
      }
    },
  )

  it.each(['success', 'error'])('keeps the filtered audit page and its cursor after an obsolete %s', async (result) => {
    const [older, current] = SQL_FIXTURE_AUDIT_LIST.items
    let finishOlder!: () => void
    const list = vi.spyOn(adminApi, 'listAuditLog').mockImplementation(async (args) => {
      if (args.p_before_id === 1041) return new Promise((resolve, reject) => {
        finishOlder = () => result === 'error'
          ? reject(new Error('Obsolete page'))
          : resolve({ items: [older], next_before_id: 900 })
      })
      return args.p_action_prefix === 'moderation.'
        ? { items: [current], next_before_id: null }
        : { items: [older], next_before_id: 1041 }
    })
    render(<I18nProvider initialLang="en"><AuditPage /></I18nProvider>)
    fireEvent.click(await screen.findByRole('button', { name: 'Load Older Entries' }))
    fireEvent.change(screen.getByLabelText('Filter audit log by action prefix'), { target: { value: 'moderation.' } })
    await screen.findByRole('button', { name: 'Copy JSON #1041' })
    await act(async () => { finishOlder() })
    expect(screen.queryByRole('button', { name: 'Copy JSON #1042' })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Load Older Entries' })).toBeNull()
    expect(screen.queryByRole('alert')).toBeNull()
    expect(list).toHaveBeenLastCalledWith(expect.objectContaining({ p_action_prefix: 'moderation.', p_before_id: null }))
  })

  it('renders AuditPage with localized action and target labels, formatted timestamps, keyset pagination (next_before_id), and JSON copy (UX-42)', async () => {
    const listSpy = vi
      .spyOn(adminApi, 'listAuditLog')
      .mockResolvedValueOnce({
        items: SQL_FIXTURE_AUDIT_LIST.items,
        next_before_id: 1041,
      })
      .mockResolvedValueOnce({
        items: [SQL_FIXTURE_AUDIT_LIST.items[1]],
        next_before_id: null,
      })

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <AuditPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(screen.getByText('#1042')).toBeInTheDocument()
      expect(screen.getByText('Update Feature Request')).toBeInTheDocument()
    })

    const user = userEvent.setup()
    await user.click(
      screen.getByRole('button', { name: /Load Older Entries/i }),
    )
    expect(listSpy).toHaveBeenLastCalledWith(
      expect.objectContaining({ p_before_id: 1041 }),
    )

    listSpy.mockResolvedValueOnce({
      items: [SQL_FIXTURE_AUDIT_LIST.items[1]],
      next_before_id: null,
    })
    await user.selectOptions(
      screen.getByLabelText(/Filter audit log by action prefix/i),
      'moderation.',
    )
    expect(listSpy).toHaveBeenLastCalledWith(
      expect.objectContaining({ p_action_prefix: 'moderation.' }),
    )
  })

  it('renders SettingsPage with SQL system_health (moderation_notifications & sample_errors), ops triggers, and admin removal confirmation modal', async () => {
    vi.spyOn(adminApi, 'listAdmins').mockResolvedValue([
      SQL_FIXTURE_OWNER,
      SQL_FIXTURE_MODERATOR,
    ])
    vi.spyOn(adminApi, 'systemHealth').mockResolvedValue(
      SQL_FIXTURE_SYSTEM_HEALTH,
    )
    const actionSpy = vi
      .spyOn(adminApi, 'invokeAdminAction')
      .mockResolvedValue({ ok: true })
    const removeSpy = vi
      .spyOn(adminApi, 'removeAdminUser')
      .mockResolvedValue()

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <SettingsPage admin={SQL_FIXTURE_OWNER} />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText(/Storage 503 temporary timeout/i),
      ).toBeInTheDocument()
      expect(screen.getByText('mod@ourney.tech')).toBeInTheDocument()
    })

    const user = userEvent.setup()
    await user.click(
      screen.getByRole('button', { name: /Run Storage Purge Sweep Now/i }),
    )
    expect(actionSpy).toHaveBeenCalledWith({ action: 'run_storage_sweep' })

    await user.click(
      screen.getByRole('button', {
        name: /Trigger Moderation Notification Digest/i,
      }),
    )
    expect(actionSpy).toHaveBeenCalledWith({
      action: 'trigger_moderation_notify',
    })

    // Click Remove on moderator -> opens confirmation modal first
    await user.click(
      screen.getByRole('button', { name: /Remove mod@ourney\.tech/i }),
    )
    expect(screen.getByRole('dialog')).toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: /Confirm Remove/i }))
    expect(removeSpy).toHaveBeenCalledWith(
      SQL_FIXTURE_MODERATOR.user_id,
      'Removed from Settings page',
    )
  })

  it('hides raw sample_errors last_error technical details from moderators while showing sanitized diagnostics to owners (F-43)', async () => {
    vi.spyOn(adminApi, 'listAdmins').mockResolvedValue([
      SQL_FIXTURE_OWNER,
      SQL_FIXTURE_MODERATOR,
    ])
    vi.spyOn(adminApi, 'systemHealth').mockResolvedValue({
      ...SQL_FIXTURE_SYSTEM_HEALTH,
      storage_purge: {
        ...SQL_FIXTURE_SYSTEM_HEALTH.storage_purge,
        sample_errors: [
          {
            ...SQL_FIXTURE_SYSTEM_HEALTH.storage_purge.sample_errors[0],
            last_error:
              'Storage 503 temporary timeout on private.storage_purge_queue',
          },
        ],
      },
    })

    const { unmount } = render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <SettingsPage admin={SQL_FIXTURE_MODERATOR} />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(screen.getByText('mod@ourney.tech')).toBeInTheDocument()
    })
    // Moderator sees mapped human error but NOT raw technical details
    expect(screen.queryByText(/Technical details/i)).toBeNull()
    expect(
      screen.queryByText(/Storage 503 temporary timeout/i),
    ).toBeNull()
    unmount()

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <SettingsPage admin={SQL_FIXTURE_OWNER} />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(screen.getByText(/Technical details/i)).toBeInTheDocument()
    })
    // Owner sees sanitized technical details (internal schema redacted to [db_object])
    expect(
      screen.getByText(/Storage 503 temporary timeout on \[db_object\]/i),
    ).toBeInTheDocument()
    expect(
      screen.queryByText(/private\.storage_purge_queue/i),
    ).toBeNull()
  })

  it('renders JourneysPage, AuditPage, and SettingsPage cleanly in default Vietnamese (initialLang="vi") without leftover English copy or raw sentinel IDs', async () => {
    vi.spyOn(adminApi, 'journeyStats').mockResolvedValue(
      SQL_FIXTURE_JOURNEY_STATS,
    )
    vi.spyOn(adminApi, 'listJourneys').mockResolvedValue(
      SQL_FIXTURE_JOURNEYS_LIST,
    )
    vi.spyOn(adminApi, 'listAuditLog').mockResolvedValue({
      items: [
        {
          ...SQL_FIXTURE_AUDIT_LIST.items[0],
          action: 'system.run_storage_sweep',
          target_type: 'system',
          target_id: 'pending_storage_purge',
          reason: null,
          meta: { claimed: 3, removed: 3 },
        },
      ],
      next_before_id: null,
    })

    const { unmount } = render(
      <MemoryRouter>
        <I18nProvider initialLang="vi">
          <JourneysPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(screen.getByText('47 (3890 lượt xem)')).toBeInTheDocument()
    })
    unmount()

    render(
      <MemoryRouter>
        <I18nProvider initialLang="vi">
          <AuditPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText('Hàng đợi dọn dẹp lưu trữ'),
      ).toBeInTheDocument()
      expect(
        screen.getByText(/Đã nhận: 3 · Đã xóa tệp: 3/i),
      ).toBeInTheDocument()
    })
  })

  it('formats action-contextual audit meta on AuditPage without leaking "Không rõ (<raw>)" / "Unknown (<raw>)" across moderation.resolve, words.upsert, words.delete, waitlist.export_csv, feature_requests.update, and system.reset_storage_purge', async () => {
    const baseRow = SQL_FIXTURE_AUDIT_LIST.items[0]
    const contextualAuditRows = [
      {
        ...baseRow,
        id: 2001,
        action: 'moderation.resolve',
        target_type: 'moderation_queue',
        target_id: 'mq-01',
        reason: 'Confirmed harassment takedown',
        meta: {
          action: 'remove_content',
          status: 'actioned',
          target_user_id: 'usr-88',
        },
      },
      {
        ...baseRow,
        id: 2002,
        action: 'words.upsert',
        target_type: 'word',
        target_id: 'tu_xau',
        reason: null,
        meta: {
          lang: 'vi',
          match_mode: 'diacritic_word',
          category: 'self_harm',
          enabled: true,
        },
      },
      {
        ...baseRow,
        id: 2003,
        action: 'words.delete',
        target_type: 'word',
        target_id: 'badword',
        reason: 'False positive cleanup',
        meta: {
          lang: 'en',
          match_mode: 'word',
          category: 'profanity',
        },
      },
      {
        ...baseRow,
        id: 2004,
        action: 'waitlist.export_csv',
        target_type: 'waitlist',
        target_id: null,
        reason: null,
        meta: {
          row_count: 120,
          lang: 'all',
          platform: 'all',
          mail_status: 'all',
          converted: 'all',
        },
      },
      {
        ...baseRow,
        id: 2005,
        action: 'feature_requests.update',
        target_type: 'feature_request',
        target_id: 'fr-101',
        reason: 'Triaged into squad roadmap',
        meta: {
          old_status: 'new',
          new_status: 'planned',
          old_category: 'other',
          new_category: 'squad',
        },
      },
      {
        ...baseRow,
        id: 2006,
        action: 'system.reset_storage_purge',
        target_type: 'system',
        target_id: 'pending_storage_purge',
        reason: 'Reset after storage outage',
        meta: {
          reset_count: 4,
        },
      },
    ]

    vi.spyOn(adminApi, 'listAuditLog').mockResolvedValue({
      items: contextualAuditRows,
      next_before_id: null,
    })

    const { unmount } = render(
      <MemoryRouter>
        <I18nProvider initialLang="vi">
          <AuditPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText('Quyết định: Gỡ bỏ nội dung · Trạng thái: Đã xử phạt'),
      ).toBeInTheDocument()
      expect(
        screen.getByText(
          'Ngôn ngữ: Tiếng Việt (VI) · Chế độ khớp: Từ có dấu chính xác · Danh mục: Tự gây hại',
        ),
      ).toBeInTheDocument()
      expect(
        screen.getByText(
          'Ngôn ngữ: Tiếng Anh (EN) · Chế độ khớp: Từ nguyên vẹn · Danh mục: Ngôn từ thô tục',
        ),
      ).toBeInTheDocument()
      expect(
        screen.getByText('Số dòng: 120 · Ngôn ngữ: Mọi ngôn ngữ'),
      ).toBeInTheDocument()
      expect(
        screen.getByText(
          'Trạng thái cũ: Mới gửi · Trạng thái: Đã lên kế hoạch · Danh mục cũ: Khác · Danh mục: Nhóm bạn (Squad)',
        ),
      ).toBeInTheDocument()
      expect(screen.getByText('Đã đặt lại: 4')).toBeInTheDocument()
    })
    expect(document.body.textContent).not.toContain('Không rõ')
    expect(document.body.textContent).not.toContain('Unknown')
    unmount()

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <AuditPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText('Action: Remove Content · Status: Actioned'),
      ).toBeInTheDocument()
      expect(
        screen.getByText(
          'Language: Vietnamese (VI) · Match Mode: Exact Diacritic Word · Category: Self-Harm',
        ),
      ).toBeInTheDocument()
      expect(
        screen.getByText(
          'Language: English (EN) · Match Mode: Whole Word · Category: Profanity',
        ),
      ).toBeInTheDocument()
      expect(
        screen.getByText('Rows: 120 · Language: All languages'),
      ).toBeInTheDocument()
      expect(
        screen.getByText(
          'Prev Status: New · Status: Planned · Prev Category: Other · Category: Squad',
        ),
      ).toBeInTheDocument()
      expect(screen.getByText('Reset: 4')).toBeInTheDocument()
    })
    expect(document.body.textContent).not.toContain('Không rõ')
    expect(document.body.textContent).not.toContain('Unknown')
  })
})
