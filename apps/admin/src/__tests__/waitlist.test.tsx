import { act, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { adminApi } from '../lib/adminRpc'
import { buildWaitlistCsv, sanitizeRawCsvString } from '../lib/csv'
import { I18nProvider } from '../lib/i18n'
import { WaitlistPage } from '../pages/WaitlistPage'
import {
  SQL_FIXTURE_MODERATOR,
  SQL_FIXTURE_OWNER,
  SQL_FIXTURE_WAITLIST_LIST,
  SQL_FIXTURE_WAITLIST_SUMMARY,
} from './fixtures'

describe('WaitlistPage, Per-Row Resend Feedback (UX-11), and CSV Protection', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
    vi.spyOn(adminApi, 'waitlistSummary').mockResolvedValue(
      SQL_FIXTURE_WAITLIST_SUMMARY,
    )
    vi.spyOn(adminApi, 'listWaitlist').mockResolvedValue(
      SQL_FIXTURE_WAITLIST_LIST,
    )
  })

  function openWaitlist() {
    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <WaitlistPage admin={SQL_FIXTURE_OWNER} />
        </I18nProvider>
      </MemoryRouter>,
    )
    return userEvent.setup()
  }

  it('hides the previous recipients and pagination while filtering and after failure, then retries only the list', async () => {
    let fail!: () => void
    const list = vi.mocked(adminApi.listWaitlist)
      .mockResolvedValueOnce({ ...SQL_FIXTURE_WAITLIST_LIST, total: 51 })
      .mockImplementationOnce(() => new Promise((_, reject) => {
        fail = () => reject(new Error('list unavailable'))
      }))
      .mockResolvedValueOnce({ total: 0, items: [] })
    const user = openWaitlist()
    await screen.findByRole('button', { name: /Resend retry\.me/ })
    expect(screen.getByRole('navigation')).toBeInTheDocument()
    await user.type(screen.getByRole('searchbox'), 'x')
    expect(screen.queryByText('retry.me@example.com')).toBeNull()
    expect(screen.queryByRole('button', { name: /^(Resend|Delete) / })).toBeNull()
    expect(screen.queryByRole('navigation')).toBeNull()
    expect(screen.getByText(/Loading waitlist/)).toBeInTheDocument()
    await act(async () => fail())
    expect(screen.queryByText(/No waitlist entries/)).toBeNull()
    expect(screen.queryByRole('button', { name: /^(Resend|Delete) / })).toBeNull()
    await user.click(screen.getByRole('button', { name: 'Retry list' }))
    await screen.findByText(/No waitlist entries/)
    expect(screen.queryByRole('alert')).toBeNull()
    expect(list).toHaveBeenLastCalledWith(expect.objectContaining({ p_search: 'x', p_offset: 0 }))
    expect(adminApi.waitlistSummary).toHaveBeenCalledTimes(1)
  })

  it('shows entries before the summary resolves and retries a failed summary without refreshing entries', async () => {
    let fail!: () => void
    vi.mocked(adminApi.waitlistSummary).mockImplementationOnce(() =>
      new Promise((_, reject) => { fail = () => reject(new Error('statistics unavailable')) }),
    )
    const user = openWaitlist()
    await screen.findByText('retry.me@example.com')
    expect(screen.getByText(/Loading waitlist statistics/)).toBeInTheDocument()
    await act(async () => fail())
    expect(screen.getByRole('alert')).toHaveTextContent(/Could not load waitlist statistics/)
    expect(screen.getByRole('button', { name: /Resend retry\.me/ })).toBeEnabled()
    screen.getByRole('button', { name: 'Retry statistics' }).focus()
    await user.keyboard('{Enter}')
    await screen.findByText('VI: 1090')
    expect(screen.getByRole('region', { name: 'Waitlist statistics' })).toHaveFocus()
    expect(screen.queryByRole('alert')).toBeNull()
    expect(adminApi.listWaitlist).toHaveBeenCalledTimes(1)
  })

  it('returns to the last valid page after deleting the only entry on page two', async () => {
    const [first, last] = SQL_FIXTURE_WAITLIST_LIST.items
    const remove = vi.spyOn(adminApi, 'deleteWaitlistEntry').mockResolvedValue()
    const list = vi.mocked(adminApi.listWaitlist).mockImplementation(async ({ p_offset }) => {
      const deleted = remove.mock.calls.length !== 0
      return { total: deleted ? 50 : 51, items: p_offset === 50 ? (deleted ? [] : [last]) : [first] }
    })
    const user = openWaitlist()
    await user.click(await screen.findByRole('button', { name: 'Next' }))
    await user.click(await screen.findByRole('button', { name: /Delete retry\.me/ }))
    await user.click(screen.getByRole('button', { name: /Confirm Delete/ }))
    await screen.findByText(first.email)
    expect(screen.queryByText(last.email)).toBeNull()
    expect(screen.queryByRole('navigation')).toBeNull()
    expect(remove).toHaveBeenCalledTimes(1)
    expect(remove).toHaveBeenCalledWith(last.id, expect.any(String))
    expect(list.mock.calls.map(([query]) => query.p_offset)).toEqual([0, 50, 50, 0])
    expect(adminApi.waitlistSummary).toHaveBeenCalledTimes(2)
  })

  it('keeps the failed filter when the last failed entry on the second page is resent', async () => {
    const last = SQL_FIXTURE_WAITLIST_LIST.items[1]
    const first = { ...last, id: 'first', email: 'first@example.com' }
    const action = vi.spyOn(adminApi, 'invokeAdminAction').mockResolvedValue({
      ok: true, attempted: 1, sent: 1, failed: 0, errors: [],
    })
    vi.mocked(adminApi.listWaitlist).mockImplementation(async ({ p_mail_status, p_offset }) => {
      if (p_mail_status !== 'failed') return { total: 0, items: [] }
      const sent = action.mock.calls.length > 0
      return { total: sent ? 50 : 51, items: p_offset === 50 ? (sent ? [] : [last]) : [first] }
    })
    const user = openWaitlist()
    await user.selectOptions(screen.getByRole('combobox', { name: 'Filter mail status' }), 'failed')
    await user.click(await screen.findByRole('button', { name: 'Next' }))
    await user.click(await screen.findByRole('button', { name: /Resend retry\.me/ }))
    await screen.findByText(first.email)
    expect(screen.getByRole('combobox', { name: 'Filter mail status' })).toHaveValue('failed')
    expect(screen.queryByText(last.email)).toBeNull()
    expect(action).toHaveBeenCalledTimes(1)
    expect(action).toHaveBeenCalledWith({ action: 'waitlist_resend', waitlist_id: last.id })
    expect(adminApi.waitlistSummary).toHaveBeenCalledTimes(2)
  })

  it('disables conflicting row actions while resending and drops the old recipient if refresh fails', async () => {
    const [a, b] = SQL_FIXTURE_WAITLIST_LIST.items
    const entries = [b, { ...b, id: a.id, email: a.email }]
    let finish!: () => void
    const send = vi.spyOn(adminApi, 'invokeAdminAction').mockImplementationOnce(
      () => new Promise(resolve => {
        finish = () => resolve({ ok: true, attempted: 1, sent: 1, failed: 0, errors: [] })
      }),
    )
    const remove = vi.spyOn(adminApi, 'deleteWaitlistEntry').mockResolvedValue()
    vi.mocked(adminApi.listWaitlist)
      .mockResolvedValueOnce({ total: 2, items: entries })
      .mockRejectedValueOnce(new Error('list unavailable'))
      .mockResolvedValueOnce({ total: 1, items: [a] })
    const user = openWaitlist()
    await user.click(await screen.findByRole('button', { name: /Resend retry\.me/ }))
    const other = screen.getByRole('button', { name: /Resend minh/ })
    expect(other).toBeDisabled()
    const openDelete = screen.getByRole('button', { name: /Delete retry\.me/ })
    expect(openDelete).toBeDisabled()
    await user.click(openDelete)
    await user.click(other)
    expect(send).toHaveBeenCalledTimes(1)
    await act(async () => finish())
    await user.click(await screen.findByRole('button', { name: 'Retry list' }))
    await screen.findByText(a.email)
    expect(screen.queryByRole('dialog')).toBeNull()
    expect(screen.queryByText(b.email)).toBeNull()
    expect(remove).not.toHaveBeenCalled()
  })

  it('keeps keyboard focus on the table region across pending pages, failures and retry', async () => {
    let rejectPage!: () => void
    vi.mocked(adminApi.listWaitlist)
      .mockResolvedValueOnce({ ...SQL_FIXTURE_WAITLIST_LIST, total: 51 })
      .mockImplementationOnce(() => new Promise((_, reject) => {
        rejectPage = () => reject(new Error('list unavailable'))
      }))
      .mockResolvedValueOnce({ total: 51, items: [SQL_FIXTURE_WAITLIST_LIST.items[1]] })
    const user = openWaitlist()
    const next = await screen.findByRole('button', { name: 'Next' })
    next.focus()
    await user.keyboard('{Enter}')
    const region = screen.getByRole('region', { name: 'Waitlist results' })
    expect(region).toHaveFocus()
    expect(region).toHaveAttribute('aria-busy', 'true')
    await act(async () => rejectPage())
    expect(region).toHaveFocus()
    const retry = await screen.findByRole('button', { name: 'Retry list' })
    retry.focus()
    await user.keyboard('{Enter}')
    await screen.findByText('retry.me@example.com')
    expect(region).toHaveFocus()
    expect(region).toHaveAttribute('aria-busy', 'false')
    expect(screen.getByText('Showing 51–51 of 51')).toBeInTheDocument()
  })

  it.each([false, true])('keeps the current search when a stale request completes (failure=%s)', async (failure) => {
    let finish!: () => void
    vi.mocked(adminApi.listWaitlist).mockImplementation(async (query) => {
      if (query.p_search === 'a') {
        return new Promise((resolve, reject) => {
          finish = () => failure ? reject(new Error('outdated error')) : resolve(SQL_FIXTURE_WAITLIST_LIST)
        })
      }
      return { total: 1, items: [{ ...SQL_FIXTURE_WAITLIST_LIST.items[0], email: 'current@example.com' }] }
    })
    render(<MemoryRouter><I18nProvider initialLang="en"><WaitlistPage admin={SQL_FIXTURE_OWNER} /></I18nProvider></MemoryRouter>)
    const user = userEvent.setup()
    await user.type(screen.getByRole('searchbox'), 'ab')
    await screen.findByText('current@example.com')
    await act(async () => { finish() })
    expect(screen.getByText('current@example.com')).toBeInTheDocument()
    expect(screen.queryByText(/outdated error/i)).toBeNull()
  })

  it('builds UTF-8 BOM CSV string and neutralizes formula injection prefixes (=, +, -, @, |, tab, cr, lf, leading spaces) (F-24)', () => {
    const csv = buildWaitlistCsv([
      {
        email: '=cmd|\' /C calc\'!A0@example.com',
        lang: 'vi',
        platforms: ['ios', 'android'],
        source: '  +HYPERLINK("http://evil")',
        created_at: '2026-11-24T05:12:00Z',
        confirmation_sent_at: '\t-2+3',
        registered_in_app: true,
      },
      {
        email: '\n=HYPERLINK("http://evil.example")',
        lang: 'en',
        platforms: '|cmd|\' /C calc\'!A0',
        source: '  |pipe_formula',
        created_at: '2026-11-24T06:00:00Z',
        confirmation_sent_at: '\nleading_lf',
        registered_in_app: false,
      },
    ])
    expect(
      csv.startsWith(
        '\uFEFFemail,lang,platforms,source,created_at,confirmation_sent_at,registered_in_app',
      ),
    ).toBe(true)
    expect(csv).toContain("'=cmd|' /C calc'!A0@example.com")
    expect(csv).toContain('\'  +HYPERLINK(""http://evil"")')
    expect(csv).toContain("'\t-2+3")
    expect(csv).toContain('"\'\n=HYPERLINK(""http://evil.example"")"')
    expect(csv).toContain("'|cmd|' /C calc'!A0")
    expect(csv).toContain("'  |pipe_formula")
    expect(csv).toContain('"\'\nleading_lf"')

    const rawFromSql =
      'email,lang,platforms,source,created_at,confirmation_sent_at,registered_in_app\n"=SUM(1,2)@example.com","vi","ios","@attacker","2026-11-24T05:12:00Z","|dde","false"\n"\n=cmd()","en","android","normal","2026-11-24T05:13:00Z","","false"'
    const sanitized = sanitizeRawCsvString(rawFromSql)
    expect(sanitized).toContain("'=SUM(1,2)@example.com")
    expect(sanitized).toContain("'@attacker")
    expect(sanitized).toContain("'|dde")
    expect(sanitized).toContain('"\'\n=cmd()"')
  })

  it('hides Resend on already sent/registered rows, shows true sent/failed counts & highlights failed rows on Resend failure, and hides owner-only Export/Delete for moderators (UX-11)', async () => {
    const debug = vi.spyOn(console, 'debug').mockImplementation(() => {})
    const actionSpy = vi
      .spyOn(adminApi, 'invokeAdminAction')
      .mockResolvedValueOnce({
        ok: true,
        attempted: 1,
        sent: 0,
        failed: 1,
        errors: [
          {
            id: 'wl-2',
            error: 'mail_not_configured: RESEND_API_KEY missing',
          },
        ],
      })
      .mockResolvedValueOnce({
        ok: true,
        attempted: 1,
        sent: 1,
        failed: 0,
        errors: [],
      })
    const deleteSpy = vi
      .spyOn(adminApi, 'deleteWaitlistEntry')
      .mockResolvedValue()

    const { unmount } = render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <WaitlistPage admin={SQL_FIXTURE_OWNER} />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText('minh.nguyen@example.com'),
      ).toBeInTheDocument()
      expect(screen.getByText('VI: 1090')).toBeInTheDocument()
      expect(screen.getByText('1274')).toBeInTheDocument()
    })

    // UX-11: wl-1 (minh.nguyen@example.com) is sent & registered -> Resend button must be hidden
    expect(
      screen.queryByRole('button', {
        name: /Resend minh\.nguyen@example\.com/i,
      }),
    ).toBeNull()

    // UX-11: wl-2 (retry.me@example.com) is failed & waiting -> Resend button is visible
    const resendBtn = screen.getByRole('button', {
      name: /Resend retry\.me@example\.com/i,
    })

    const user = userEvent.setup()
    // 1st click: returns sent: 0, failed: 1 -> error alert + failed row highlighted
    await user.click(resendBtn)
    expect(actionSpy).toHaveBeenCalledWith({
      action: 'waitlist_resend',
      waitlist_id: 'wl-2',
    })
    await waitFor(() => {
      expect(screen.getByRole('alert')).toHaveTextContent(
        /Sent 0, failed 1/i,
      )
    })
    expect(debug.mock.calls).toEqual([['[OurneyAdmin Action Error] waitlist_resend']])
    const failedRowEl = screen
      .getByText('retry.me@example.com')
      .closest('tr')
    expect(failedRowEl).toHaveClass('failed-row')

    // 2nd click: returns sent: 1, failed: 0 -> success status banner + highlight cleared
    await user.click(
      screen.getByRole('button', {
        name: /Resend retry\.me@example\.com/i,
      }),
    )
    await waitFor(() => {
      expect(screen.getByRole('status')).toHaveTextContent(
        /Sent 1, failed 0/i,
      )
    })

    await user.click(
      screen.getByRole('button', {
        name: /Delete minh\.nguyen@example\.com/i,
      }),
    )
    await user.click(screen.getByRole('button', { name: /Confirm Delete/i }))
    expect(deleteSpy).toHaveBeenCalledWith(
      'wl-1',
      'Removed by owner on request',
    )

    unmount()

    // Moderator RBAC check: Export CSV and Delete row buttons are hidden
    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <WaitlistPage admin={SQL_FIXTURE_MODERATOR} />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText('minh.nguyen@example.com'),
      ).toBeInTheDocument()
    })
    expect(screen.queryByRole('button', { name: /Export CSV/i })).toBeNull()
    expect(
      screen.queryByRole('button', {
        name: /Delete minh\.nguyen@example\.com/i,
      }),
    ).toBeNull()
  })

  it('handles partial bulk retry failure (sent: 1, failed: 1) by showing warning banner, highlighting only the failed row, and re-translating failedRows when language changes', async () => {
    vi.spyOn(adminApi, 'listWaitlist').mockResolvedValue({
      total: 2,
      items: [
        {
          id: 'wl-a',
          email: 'ok.retry@example.com',
          lang: 'vi',
          platforms: ['ios'],
          source: 'landing',
          created_at: '2026-11-24T05:00:00Z',
          confirmation_sent_at: null,
          confirmation_error: 'resend_503: temporary outage',
          mail_status: 'failed',
          registered_in_app: false,
        },
        {
          id: 'wl-b',
          email: 'still.failing@example.com',
          lang: 'vi',
          platforms: ['android'],
          source: 'landing',
          created_at: '2026-11-24T05:01:00Z',
          confirmation_sent_at: null,
          confirmation_error: 'resend_429: {"name":"rate_limit_exceeded"}',
          mail_status: 'failed',
          registered_in_app: false,
        },
      ],
    })

    const debug = vi.spyOn(console, 'debug').mockImplementation(() => {})
    vi.spyOn(adminApi, 'invokeAdminAction').mockResolvedValueOnce({
      ok: true,
      attempted: 2,
      sent: 1,
      failed: 1,
      errors: [
        {
          id: 'wl-b',
          error: 'resend_429: {"name":"rate_limit_exceeded"}',
        },
      ],
    })

    render(
      <MemoryRouter>
        <I18nProvider initialLang="vi">
          <WaitlistPage admin={SQL_FIXTURE_OWNER} />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(screen.getByText('ok.retry@example.com')).toBeInTheDocument()
      expect(screen.getByText('still.failing@example.com')).toBeInTheDocument()
    })

    const user = userEvent.setup()
    await user.click(
      screen.getByRole('button', { name: /Gửi lại hàng loạt email lỗi/i }),
    )

    await waitFor(() => {
      const warnBanner = screen.getByRole('alert')
      expect(warnBanner).toHaveClass('warn')
      expect(warnBanner).toHaveTextContent(/Đã gửi 1, lỗi 1/i)
      expect(warnBanner).toHaveTextContent(/giới hạn tần suất/i)
    })

    expect(debug.mock.calls).toEqual([['[OurneyAdmin Action Error] waitlist_resend_failed']])
    const sentRow = screen.getByText('ok.retry@example.com').closest('tr')
    const failedRow = screen
      .getByText('still.failing@example.com')
      .closest('tr')
    expect(sentRow).not.toHaveClass('failed-row')
    expect(failedRow).toHaveClass('failed-row')
    expect(failedRow).toHaveTextContent(/Chi tiết kỹ thuật/i)
  })
})
