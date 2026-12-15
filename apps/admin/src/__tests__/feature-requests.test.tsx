import { act, fireEvent, render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import {
  adminApi,
  isFeatureRequestsNotInstalledError,
} from '../lib/adminRpc'
import { I18nProvider } from '../lib/i18n'
import { FeatureRequestsPage } from '../pages/FeatureRequestsPage'
import {
  SQL_FIXTURE_FILTER_PASS,
  SQL_FIXTURE_FR_DETAIL,
  SQL_FIXTURE_FR_LIST,
  SQL_FIXTURE_FR_STATS,
} from './fixtures'

describe('FeatureRequestsPage', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
  })

  it('only lets the selected request receive a public reply when details arrive late', async () => {
    const [first, second] = SQL_FIXTURE_FR_LIST.items
    const secondDetail = { ...SQL_FIXTURE_FR_DETAIL, ...second }
    let finishSecond!: (value: typeof secondDetail) => void
    const pendingSecond = new Promise<typeof secondDetail>((resolve) => { finishSecond = resolve })
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    vi.spyOn(adminApi, 'listFeatureRequests').mockResolvedValue(SQL_FIXTURE_FR_LIST)
    vi.spyOn(adminApi, 'getFeatureRequestDetail')
      .mockImplementation(async (id) => id === second.id ? pendingSecond : SQL_FIXTURE_FR_DETAIL)
    const update = vi.spyOn(adminApi, 'updateFeatureRequest').mockResolvedValue()
    render(<MemoryRouter><I18nProvider initialLang="en"><FeatureRequestsPage /></I18nProvider></MemoryRouter>)

    await screen.findByRole('heading', { name: first.title })
    fireEvent.click(screen.getByRole('row', { name: new RegExp(second.title) }))
    const staleSave = screen.queryByRole('button', { name: /Save Update/i })
    if (staleSave) fireEvent.click(staleSave)
    expect(update).not.toHaveBeenCalled()
    expect(screen.queryByRole('heading', { name: first.title })).toBeNull()

    await act(async () => { finishSecond(secondDetail) })
    await screen.findByRole('heading', { name: second.title })
    fireEvent.change(screen.getByLabelText(/Official Ourney Public Reply/i), { target: { value: 'Reply for B' } })
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: /Save Update/i })) })
    expect(update).toHaveBeenCalledWith(expect.objectContaining({ p_id: second.id, p_admin_reply: 'Reply for B' }))
  })

  it('requires a visible target before merging after the canonical search changes', async () => {
    const [source, target] = SQL_FIXTURE_FR_LIST.items
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    vi.spyOn(adminApi, 'listFeatureRequests').mockImplementation(async (args) =>
      args.p_search ? { items: [], total: 0 } : SQL_FIXTURE_FR_LIST)
    vi.spyOn(adminApi, 'getFeatureRequestDetail').mockImplementation(async (id) =>
      id === target.id ? { ...SQL_FIXTURE_FR_DETAIL, ...target } : SQL_FIXTURE_FR_DETAIL)
    const merge = vi.spyOn(adminApi, 'mergeFeatureRequest').mockResolvedValue()
    render(<MemoryRouter><I18nProvider initialLang="en"><FeatureRequestsPage /></I18nProvider></MemoryRouter>)
    fireEvent.click(await screen.findByRole('button', { name: /Merge into Canonical Request/i }))
    const dropdown = screen.getByRole('combobox', { name: 'Select canonical target' })
    fireEvent.change(dropdown, { target: { value: target.id } })
    await act(async () => {
      fireEvent.change(screen.getByLabelText(/Search canonical target requests/i), { target: { value: 'absent' } })
    })
    const confirm = screen.getByRole('button', { name: 'Confirm Merge' })
    await act(async () => { fireEvent.click(confirm) })
    expect(merge).not.toHaveBeenCalled()
    expect(confirm).toBeDisabled()
    expect(dropdown).toHaveValue('')
    expect(screen.queryByRole('option', { name: new RegExp(target.title) })).toBeNull()
    fireEvent.change(screen.getByLabelText(/Search canonical target requests/i), { target: { value: '' } })
    await screen.findByRole('option', { name: new RegExp(target.title) })
    fireEvent.change(dropdown, { target: { value: target.id } })
    await act(async () => { fireEvent.click(confirm) })
    expect(merge).toHaveBeenCalledWith(expect.objectContaining({ p_source_id: source.id, p_target_id: target.id }))
  })

  it('keeps the submitted draft read-only until Save completes, then accepts the next edit', async () => {
    let finishSave!: () => void
    const pending = new Promise<void>((resolve) => { finishSave = resolve })
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    vi.spyOn(adminApi, 'listFeatureRequests').mockResolvedValue(SQL_FIXTURE_FR_LIST)
    vi.spyOn(adminApi, 'getFeatureRequestDetail').mockResolvedValue(SQL_FIXTURE_FR_DETAIL)
    const update = vi.spyOn(adminApi, 'updateFeatureRequest').mockReturnValueOnce(pending).mockResolvedValue()
    render(<MemoryRouter><I18nProvider initialLang="en"><FeatureRequestsPage /></I18nProvider></MemoryRouter>)
    const reply = await screen.findByLabelText(/Official Ourney Public Reply/i)
    const user = userEvent.setup()
    fireEvent.change(reply, { target: { value: 'First reply' } })
    fireEvent.click(screen.getByRole('button', { name: /Save Update/i }))
    await user.type(reply, ' edited')
    const whileSaving = (reply as HTMLTextAreaElement).value
    await act(async () => { finishSave() })
    expect(reply).toHaveValue(whileSaving)
    expect(whileSaving).toBe('First reply')
    await user.type(reply, ' revised')
    await user.click(screen.getByRole('button', { name: /Save Update/i }))
    expect(update).toHaveBeenLastCalledWith(expect.objectContaining({ p_id: SQL_FIXTURE_FR_DETAIL.id, p_admin_reply: 'First reply revised' }))
  })

  it.each(['text', 'selection'])('discards a content check after changing the %s', async (change) => {
    const [first, second] = SQL_FIXTURE_FR_LIST.items
    let finishCheck!: (value: typeof SQL_FIXTURE_FILTER_PASS) => void
    const pending = new Promise<typeof SQL_FIXTURE_FILTER_PASS>((resolve) => { finishCheck = resolve })
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    vi.spyOn(adminApi, 'listFeatureRequests').mockResolvedValue(SQL_FIXTURE_FR_LIST)
    vi.spyOn(adminApi, 'getFeatureRequestDetail').mockImplementation(async (id) =>
      id === second.id ? { ...SQL_FIXTURE_FR_DETAIL, ...second } : SQL_FIXTURE_FR_DETAIL)
    const check = vi.spyOn(adminApi, 'testContentFilter').mockReturnValueOnce(pending).mockResolvedValue(SQL_FIXTURE_FILTER_PASS)
    render(<MemoryRouter><I18nProvider initialLang="en"><FeatureRequestsPage /></I18nProvider></MemoryRouter>)
    await screen.findByRole('heading', { name: first.title })
    fireEvent.click(screen.getByRole('button', { name: 'Check Content Filter' }))
    if (change === 'selection') {
      fireEvent.click(screen.getByRole('row', { name: new RegExp(second.title) }))
      await screen.findByRole('heading', { name: second.title })
    }
    fireEvent.change(screen.getByLabelText(/Official Ourney Public Reply/i), { target: { value: 'Different reply' } })
    await act(async () => { finishCheck(SQL_FIXTURE_FILTER_PASS) })
    expect(screen.queryByText(/PASS: Reply text is clean/i)).toBeNull()
    await act(async () => { fireEvent.click(screen.getByRole('button', { name: 'Check Content Filter' })) })
    expect(check).toHaveBeenLastCalledWith('Different reply')
    expect(screen.getByText(/PASS: Reply text is clean/i)).toBeInTheDocument()
  })

  it.each(['success', 'failure'])('ignores a delayed detail %s after selecting a different request', async (outcome) => {
    const [first, second] = SQL_FIXTURE_FR_LIST.items
    let settle!: () => void
    const pending = new Promise<typeof SQL_FIXTURE_FR_DETAIL>((resolve, reject) => {
      settle = () => outcome === 'success' ? resolve(SQL_FIXTURE_FR_DETAIL) : reject(new Error('Obsolete detail'))
    })
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    vi.spyOn(adminApi, 'listFeatureRequests').mockResolvedValue(SQL_FIXTURE_FR_LIST)
    const detail = vi.spyOn(adminApi, 'getFeatureRequestDetail').mockImplementation(async (id) =>
      id === first.id ? pending : { ...SQL_FIXTURE_FR_DETAIL, ...second })
    render(<MemoryRouter><I18nProvider initialLang="en"><FeatureRequestsPage /></I18nProvider></MemoryRouter>)
    await waitFor(() => expect(detail).toHaveBeenCalledWith(first.id))
    fireEvent.click(screen.getByRole('row', { name: new RegExp(second.title) }))
    await screen.findByRole('heading', { name: second.title })
    await act(async () => { settle() })
    expect(screen.getByRole('heading', { name: second.title })).toBeInTheDocument()
    expect(screen.queryByRole('alert')).toBeNull()
  })

  it('keeps a short filtered list and its selection when an older page finishes', async () => {
    const [first, second] = SQL_FIXTURE_FR_LIST.items
    const page = { items: [first], total: 100 }
    let finishPage!: (value: typeof page) => void
    const pending = new Promise<typeof page>((resolve) => { finishPage = resolve })
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    const list = vi.spyOn(adminApi, 'listFeatureRequests').mockImplementation(async (args) => {
      if (args.p_offset === 50) return pending
      if (args.p_search) return { items: [second], total: 1 }
      return page
    })
    vi.spyOn(adminApi, 'getFeatureRequestDetail').mockImplementation(async (id) =>
      id === second.id ? { ...SQL_FIXTURE_FR_DETAIL, ...second } : SQL_FIXTURE_FR_DETAIL)
    render(<MemoryRouter><I18nProvider initialLang="en"><FeatureRequestsPage /></I18nProvider></MemoryRouter>)
    fireEvent.click(await screen.findByRole('button', { name: 'Next' }))
    fireEvent.change(screen.getByLabelText('Search feature requests'), { target: { value: second.title } })
    await screen.findByRole('heading', { name: second.title })
    await act(async () => { finishPage(page) })
    expect(list).toHaveBeenLastCalledWith(expect.objectContaining({ p_search: second.title, p_offset: 0 }))
    expect(screen.getByRole('heading', { name: second.title })).toBeInTheDocument()
    expect(screen.queryByRole('row', { name: new RegExp(first.title) })).toBeNull()
    expect(screen.queryByRole('button', { name: 'Next' })).toBeNull()
  })

  it('refreshes the current list without replacing another request after a pending save', async () => {
    const [first, second] = SQL_FIXTURE_FR_LIST.items
    let finishSave!: () => void
    const pending = new Promise<void>((resolve) => { finishSave = resolve })
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    const list = vi.spyOn(adminApi, 'listFeatureRequests').mockResolvedValue(SQL_FIXTURE_FR_LIST)
    vi.spyOn(adminApi, 'getFeatureRequestDetail').mockImplementation(async (id) =>
      id === second.id ? { ...SQL_FIXTURE_FR_DETAIL, ...second } : SQL_FIXTURE_FR_DETAIL)
    const update = vi.spyOn(adminApi, 'updateFeatureRequest').mockReturnValueOnce(pending).mockResolvedValue()
    render(<MemoryRouter><I18nProvider initialLang="en"><FeatureRequestsPage /></I18nProvider></MemoryRouter>)
    await screen.findByRole('heading', { name: first.title })
    fireEvent.change(screen.getByLabelText(/Official Ourney Public Reply/i), { target: { value: 'Reply for A' } })
    fireEvent.click(screen.getByRole('button', { name: /Save Update/i }))
    fireEvent.click(screen.getByRole('row', { name: new RegExp(second.title) }))
    await screen.findByRole('heading', { name: second.title })
    await act(async () => { finishSave() })
    expect(list).toHaveBeenCalledTimes(2)
    expect(screen.getByRole('heading', { name: second.title })).toBeInTheDocument()
    expect(screen.getByLabelText(/Official Ourney Public Reply/i)).not.toHaveValue('Reply for A')
    expect(update).toHaveBeenCalledTimes(1)
    expect(update).toHaveBeenLastCalledWith(expect.objectContaining({ p_id: first.id, p_admin_reply: 'Reply for A' }))
  })

  it('renders graceful not-installed empty state without leaking migration numbers or PostgREST codes when RPC returns PGRST202 / 404', async () => {
    const notFoundErr = Object.assign(
      new Error('Could not find the function admin.list_feature_requests'),
      { code: 'PGRST202', status: 404 },
    )
    const constraintErr = Object.assign(
      new Error(
        'new row for relation "feature_requests" violates check constraint',
      ),
      { code: '23514' },
    )
    expect(isFeatureRequestsNotInstalledError(notFoundErr)).toBe(true)
    expect(isFeatureRequestsNotInstalledError(constraintErr)).toBe(false)

    vi.spyOn(adminApi, 'featureRequestStats').mockRejectedValue(notFoundErr)
    vi.spyOn(adminApi, 'listFeatureRequests').mockRejectedValue(notFoundErr)

    render(
      <MemoryRouter>
        <I18nProvider initialLang="vi">
          <FeatureRequestsPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText(/Tính năng Đề xuất chưa được kích hoạt/i),
      ).toBeInTheDocument()
    })
    expect(screen.queryByText(/Migration 0024/i)).toBeNull()
    expect(screen.queryByText(/PGRST202/i)).toBeNull()
  })

  it('uses section 4.4B RPCs, deduplicates overlapping voter estimates on merge, supports content filter dry-run, and requires confirmation for Hide Request and Clear Reply (UX-28)', async () => {
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(
      SQL_FIXTURE_FR_STATS,
    )
    vi.spyOn(adminApi, 'listFeatureRequests').mockResolvedValue(
      SQL_FIXTURE_FR_LIST,
    )
    vi.spyOn(adminApi, 'getFeatureRequestDetail').mockImplementation(
      async (id) => {
        if (id === 'fr-102') {
          return {
            ...SQL_FIXTURE_FR_LIST.items[1],
            merged_children: [],
            reports: [],
            voters: [
              {
                user_id: 'usr-10',
                username: 'linh_ielts',
                display_name: 'Linh Nguyễn',
                is_author: false,
                voted_at: '2026-11-15T08:00:00Z',
              },
            ],
          }
        }
        return SQL_FIXTURE_FR_DETAIL
      },
    )
    vi.spyOn(adminApi, 'testContentFilter').mockResolvedValue(
      SQL_FIXTURE_FILTER_PASS,
    )
    const updateSpy = vi
      .spyOn(adminApi, 'updateFeatureRequest')
      .mockResolvedValue()
    const mergeSpy = vi
      .spyOn(adminApi, 'mergeFeatureRequest')
      .mockResolvedValue()

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <FeatureRequestsPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByRole('button', {
          name: /Save Update/i,
        }),
      ).toBeInTheDocument()
    })

    const user = userEvent.setup()
    await user.click(
      screen.getByRole('button', { name: /Check Content Filter/i }),
    )
    await waitFor(() => {
      expect(
        screen.getByText(/PASS: Reply text is clean/i),
      ).toBeInTheDocument()
    })

    await user.click(screen.getByRole('button', { name: /Save Update/i }))
    expect(updateSpy).toHaveBeenCalledWith({
      p_id: 'fr-101',
      p_status: 'planned',
      p_category: 'squad',
      p_admin_reply:
        'Đội ngũ Ourney đang thiết kế Widget Lock Screen cho bản iOS 1.1 vào tháng tới.',
      p_hidden: false,
      p_reason: null,
    })

    // UX-28: Hide Request requires confirmation modal and does NOT commit unsaved status draft
    updateSpy.mockClear()
    await user.selectOptions(
      screen.getByLabelText(/Select roadmap status/i),
      'declined',
    )
    await user.click(screen.getByRole('button', { name: /Hide Request/i }))
    expect(updateSpy).not.toHaveBeenCalled()
    expect(screen.getByRole('dialog')).toBeInTheDocument()
    await user.click(
      screen.getByRole('button', { name: /Confirm Hide Request/i }),
    )
    expect(updateSpy).toHaveBeenCalledWith({
      p_id: 'fr-101',
      p_status: 'planned',
      p_category: 'squad',
      p_admin_reply:
        'Đội ngũ Ourney đang thiết kế Widget Lock Screen cho bản iOS 1.1 vào tháng tới.',
      p_hidden: true,
      p_reason: 'Hidden from public roadmap via Admin Console',
    })

    // UX-28: Clear Reply requires confirmation modal
    updateSpy.mockClear()
    await user.click(screen.getByRole('button', { name: /Clear Reply/i }))
    expect(updateSpy).not.toHaveBeenCalled()
    expect(screen.getByRole('dialog')).toBeInTheDocument()
    await user.click(
      screen.getByRole('button', { name: /Confirm Clear Reply/i }),
    )
    expect(updateSpy).toHaveBeenCalledWith(
      expect.objectContaining({
        p_id: 'fr-101',
        p_admin_reply: null,
      }),
    )

    await user.click(
      screen.getByRole('button', { name: /Merge into Canonical Request/i }),
    )

    await user.selectOptions(
      screen.getByLabelText(/Select canonical target/i),
      'fr-102',
    )
    // 68 + 54 - 1 overlapping voter (usr-10) = 121 unique votes
    await waitFor(() => {
      expect(screen.getByText('121 votes')).toBeInTheDocument()
    })

    await user.click(screen.getByRole('button', { name: /Confirm Merge/i }))
    expect(mergeSpy).toHaveBeenCalledWith({
      p_source_id: 'fr-101',
      p_target_id: 'fr-102',
      p_reason: 'Merged duplicate request',
    })
  })

  it('refreshes detail state after Save Update so subsequent Hide Request or Clear Reply does not revert saved edits (F-15), and wires Visibility select on All Active tab + modal error inside dialog (F-42)', async () => {
    let currentDetail = { ...SQL_FIXTURE_FR_DETAIL }
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(
      SQL_FIXTURE_FR_STATS,
    )
    const listSpy = vi
      .spyOn(adminApi, 'listFeatureRequests')
      .mockResolvedValue(SQL_FIXTURE_FR_LIST)
    const detailSpy = vi
      .spyOn(adminApi, 'getFeatureRequestDetail')
      .mockImplementation(async () => currentDetail)
    const updateSpy = vi
      .spyOn(adminApi, 'updateFeatureRequest')
      .mockImplementation(async (payload) => {
        currentDetail = {
          ...currentDetail,
          status: payload.p_status,
          category: payload.p_category,
          admin_reply: payload.p_admin_reply ?? null,
          hidden: payload.p_hidden,
        }
      })

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <FeatureRequestsPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByRole('button', { name: /Save Update/i }),
      ).toBeInTheDocument()
    })

    const user = userEvent.setup()

    // F-42: Visibility select controls p_visibility on All Active tab
    const visSelect = screen.getByLabelText(/Filter visibility/i)
    expect(visSelect).not.toBeDisabled()
    await user.selectOptions(visSelect, 'all')
    await waitFor(() => {
      expect(listSpy).toHaveBeenLastCalledWith(
        expect.objectContaining({
          p_status: 'all_active',
          p_visibility: 'all',
        }),
      )
    })

    // F-42: Switching to Merged tab pins and disables Visibility select
    await user.click(screen.getByRole('tab', { name: /Merged Duplicates/i }))
    expect(visSelect).toBeDisabled()
    expect(visSelect).toHaveValue('merged')
    let releaseDetail!: (value: typeof currentDetail) => void
    const pendingDetail = new Promise<typeof currentDetail>((resolve) => { releaseDetail = resolve })
    detailSpy.mockReturnValueOnce(pendingDetail)
    await user.click(screen.getByRole('tab', { name: /All Active/i }))
    expect(visSelect).not.toBeDisabled()

    // F-15: Save status = 'in_progress' and a new reply, then Hide Request must preserve 'in_progress' and new reply
    expect(screen.queryByLabelText(/Select roadmap status/i)).not.toBeInTheDocument()
    releaseDetail(currentDetail)
    const statusSelect = await screen.findByLabelText(/Select roadmap status/i)
    await user.selectOptions(statusSelect, 'in_progress')
    const replyInput = screen.getByLabelText(/Official Ourney Public Reply/i)
    await user.clear(replyInput)
    await user.type(replyInput, 'Shipped in beta build 42')
    await user.click(screen.getByRole('button', { name: /Save Update/i }))

    await waitFor(() => {
      expect(updateSpy).toHaveBeenCalledWith(
        expect.objectContaining({
          p_id: 'fr-101',
          p_status: 'in_progress',
          p_admin_reply: 'Shipped in beta build 42',
        }),
      )
      expect(detailSpy).toHaveBeenCalledWith('fr-101')
    })

    updateSpy.mockClear()
    await user.click(screen.getByRole('button', { name: /Hide Request/i }))
    await user.click(
      screen.getByRole('button', { name: /Confirm Hide Request/i }),
    )

    expect(updateSpy).toHaveBeenCalledWith({
      p_id: 'fr-101',
      p_status: 'in_progress',
      p_category: 'squad',
      p_admin_reply: 'Shipped in beta build 42',
      p_hidden: true,
      p_reason: 'Hidden from public roadmap via Admin Console',
    })

    // F-42: Failed modal RPC renders error alert inside open modal dialog
    updateSpy.mockRejectedValueOnce(
      Object.assign(new Error('rate_limited'), { code: 'P0001' }),
    )
    await user.click(screen.getByRole('button', { name: /Clear Reply/i }))
    await user.click(
      screen.getByRole('button', { name: /Confirm Clear Reply/i }),
    )
    await waitFor(() => {
      const dialog = screen.getByRole('dialog')
      expect(dialog).toHaveTextContent(/Rate limit exceeded/i)
    })
  })
})
