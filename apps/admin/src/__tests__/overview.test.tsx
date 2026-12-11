import { act, render, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { adminApi, type FeatureRequestStats, type OverviewStats } from '../lib/adminRpc'
import { I18nProvider, useI18n } from '../lib/i18n'
import { OverviewPage } from '../pages/OverviewPage'
import { SQL_FIXTURE_FR_STATS, SQL_FIXTURE_OVERVIEW } from './fixtures'

function ThemeHarness() {
  const { theme, toggleTheme } = useI18n()
  return (
    <div>
      <button type="button" onClick={toggleTheme}>
        Switch Theme ({theme})
      </button>
      <OverviewPage />
    </div>
  )
}

describe('OverviewPage', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
  })

  it('renders SQL-shaped overview_stats KPIs, urgent SLA banner, and SVG bars with zero NaN attributes', async () => {
    vi.spyOn(adminApi, 'overviewStats').mockResolvedValue(SQL_FIXTURE_OVERVIEW)
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(
      SQL_FIXTURE_FR_STATS,
    )

    const { container } = render(
      <MemoryRouter>
        <I18nProvider initialLang="en" initialTheme="light">
          <ThemeHarness />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText(/2 open moderation reports/i),
      ).toBeInTheDocument()
    })

    expect(screen.getByText('482')).toBeInTheDocument()
    expect(screen.getByText('1,280')).toBeInTheDocument()
    expect(adminApi.featureRequestStats).not.toHaveBeenCalled()
    const requests = within(screen.getByRole('article', { name: 'Feature requests' }))
    expect(requests.getByText('New in the last 7 days')).toBeInTheDocument()
    expect(requests.getByText('11')).toBeInTheDocument()
    const activity = screen.getByRole('article', { name: 'Active users' })
    expect(activity).toHaveTextContent('214Last 24 hours')
    expect(activity).toHaveTextContent('Last 7 days368')
    expect(activity).toHaveTextContent('Last 30 days455')
    expect(screen.getByText('30 days · Asia/Ho_Chi_Minh')).toBeInTheDocument()
    expect(screen.getByText(/Top Voted Feature Requests/i)).toBeInTheDocument()
    expect(screen.getByText(/7-Day Activation Funnel/i)).toBeInTheDocument()
    expect(screen.getByText(/Posted 1st Check-in/i)).toBeInTheDocument()
    expect(screen.getByText(/Weekly Cohort Retention/i)).toBeInTheDocument()
    expect(screen.getAllByText('Pending').length).toBeGreaterThan(0)
    expect(screen.getAllByText('0%').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Unavailable').length).toBeGreaterThan(0)

    const daily = within(screen.getByRole('table', { name: 'Daily growth values', hidden: true }))
    expect(daily.getByText('11/24/2026').parentElement).toHaveTextContent('11/24/20261939')

    const rects = Array.from(container.querySelectorAll('svg rect'))
    expect(rects.length).toBeGreaterThan(5)
    for (const rect of rects) {
      expect(rect.getAttribute('y')).not.toContain('NaN')
      expect(rect.getAttribute('height')).not.toContain('NaN')
    }

    const user = userEvent.setup()
    await user.click(screen.getByRole('button', { name: /Switch Theme/i }))
    expect(document.documentElement.dataset.theme).toBe('dark')
  })

  it('keeps the latest trend window when an earlier request resolves last', async () => {
    let resolveInitial!: (stats: OverviewStats) => void
    const initial = new Promise<OverviewStats>((resolve) => { resolveInitial = resolve })
    const latest = {
      ...SQL_FIXTURE_OVERVIEW,
      days: 7,
      kpis: {
        ...SQL_FIXTURE_OVERVIEW.kpis,
        users: { ...SQL_FIXTURE_OVERVIEW.kpis.users, live_profiles: 831 },
      },
    }
    const overview = vi.spyOn(adminApi, 'overviewStats')
      .mockReturnValueOnce(initial)
      .mockResolvedValueOnce(latest)
    vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue(SQL_FIXTURE_FR_STATS)
    render(
      <MemoryRouter><I18nProvider initialLang="en"><OverviewPage /></I18nProvider></MemoryRouter>,
    )

    await userEvent.selectOptions(screen.getByRole('combobox', { name: /window/i }), '7')
    expect(await screen.findByText('831')).toBeInTheDocument()
    await act(async () => resolveInitial(SQL_FIXTURE_OVERVIEW))
    expect(overview).toHaveBeenLastCalledWith(7, 'Asia/Ho_Chi_Minh')
    expect(screen.getByText('831')).toBeInTheDocument()
    expect(screen.queryByText('482')).toBeNull()
  })

  it.each([
    { control: 'Trend window', value: '7', days: 7, timezone: 'Asia/Ho_Chi_Minh' },
    { control: 'Report timezone', value: 'UTC', days: 30, timezone: 'UTC' },
  ])('hides the previous report and retries the selected $control after a failure', async ({
    control, value, days, timezone,
  }) => {
    let failRequest!: (error: Error) => void
    const pending = new Promise<OverviewStats>((_, reject) => { failRequest = reject })
    const updated = {
      ...SQL_FIXTURE_OVERVIEW, days, timezone,
      kpis: {
        ...SQL_FIXTURE_OVERVIEW.kpis,
        users: { ...SQL_FIXTURE_OVERVIEW.kpis.users, live_profiles: 831 },
      },
    }
    const overview = vi.spyOn(adminApi, 'overviewStats')
      .mockResolvedValueOnce(SQL_FIXTURE_OVERVIEW)
      .mockReturnValueOnce(pending)
      .mockResolvedValueOnce(updated)
    render(<MemoryRouter><I18nProvider initialLang="en"><OverviewPage /></I18nProvider></MemoryRouter>)

    expect(await screen.findByText('482')).toBeInTheDocument()
    const field = screen.getByRole('combobox', { name: control })
    await userEvent.selectOptions(field, value)
    expect(screen.getByText('Loading operations overview...')).toBeInTheDocument()
    expect(screen.queryByText('482')).not.toBeInTheDocument()
    await act(async () => failRequest(new TypeError('Failed to fetch')))
    expect(await screen.findByRole('alert')).toHaveTextContent(`Could not load the ${days}-day report (${timezone}).`)
    expect(field).toHaveValue(value)
    expect(screen.queryByText('482')).not.toBeInTheDocument()
    expect(screen.queryByText(/Snapshot as of/i)).not.toBeInTheDocument()
    expect(screen.queryByRole('heading', { name: 'Daily trends' })).not.toBeInTheDocument()

    await userEvent.click(screen.getByRole('button', { name: 'Refresh' }))
    expect(await screen.findByText('831')).toBeInTheDocument()
    expect(screen.getByText(`${days} days · ${timezone}`)).toBeInTheDocument()
    expect(overview).toHaveBeenLastCalledWith(days, timezone)
    expect(screen.queryByRole('alert')).not.toBeInTheDocument()
  })

  it('labels the last successful snapshot when refreshing the same report fails', async () => {
    vi.spyOn(adminApi, 'overviewStats')
      .mockResolvedValueOnce(SQL_FIXTURE_OVERVIEW)
      .mockRejectedValueOnce(new TypeError('Failed to fetch'))
    render(<MemoryRouter><I18nProvider initialLang="en"><OverviewPage /></I18nProvider></MemoryRouter>)

    expect(await screen.findByText('482')).toBeInTheDocument()
    await userEvent.click(screen.getByRole('button', { name: 'Refresh' }))
    expect(await screen.findByRole('alert')).toHaveTextContent('Showing the last successful snapshot.')
    expect(screen.getByText('482')).toBeInTheDocument()
    expect(screen.getByText('30 days · Asia/Ho_Chi_Minh')).toBeInTheDocument()
  })

  it('reads feature metrics separately when the overview lacks them', async () => {
    vi.spyOn(adminApi, 'overviewStats').mockResolvedValue({
      ...SQL_FIXTURE_OVERVIEW,
      kpis: { ...SQL_FIXTURE_OVERVIEW.kpis, feature_requests: null },
    })
    const fallback = vi.spyOn(adminApi, 'featureRequestStats').mockResolvedValue({
      ...SQL_FIXTURE_FR_STATS, new_this_week: 26, top_voted: [],
    })
    render(<MemoryRouter><I18nProvider initialLang="en"><OverviewPage /></I18nProvider></MemoryRouter>)
    const card = within(await screen.findByRole('article', { name: 'Feature requests' }))
    expect(await card.findByText('26')).toBeInTheDocument()
    expect(screen.getByText('No open feature requests yet.')).toBeInTheDocument()
    expect(fallback).toHaveBeenCalledTimes(1)
  })

  it('keeps the overview usable when request statistics fail temporarily and recovers on retry', async () => {
    const overview = vi.spyOn(adminApi, 'overviewStats').mockResolvedValue({
      ...SQL_FIXTURE_OVERVIEW,
      kpis: { ...SQL_FIXTURE_OVERVIEW.kpis, feature_requests: null },
    })
    const fallback = vi.spyOn(adminApi, 'featureRequestStats')
      .mockRejectedValueOnce(new TypeError('Failed to fetch'))
      .mockResolvedValueOnce({ ...SQL_FIXTURE_FR_STATS, new_this_week: 67 })
    render(<MemoryRouter><I18nProvider initialLang="en"><OverviewPage /></I18nProvider></MemoryRouter>)
    expect(await screen.findByText('Feature request data could not be loaded.')).toBeInTheDocument()
    expect(screen.getByRole('article', { name: 'User profiles' })).toHaveTextContent('482')
    expect(screen.queryByText(/not enabled on this system/i)).toBeNull()
    await userEvent.click(screen.getByRole('button', { name: 'Retry feature requests' }))
    expect(await screen.findByText('67')).toBeInTheDocument()
    expect(screen.queryByText('Feature request data could not be loaded.')).toBeNull()
    expect(fallback).toHaveBeenCalledTimes(2)
    expect(overview).toHaveBeenCalledTimes(1)
  })

  it('refreshes the report while optional data is pending and ignores the superseded reply', async () => {
    let finishLookup!: (stats: FeatureRequestStats) => void
    const pending = new Promise<FeatureRequestStats>((resolve) => { finishLookup = resolve })
    vi.spyOn(adminApi, 'overviewStats')
      .mockResolvedValueOnce({
        ...SQL_FIXTURE_OVERVIEW,
        kpis: { ...SQL_FIXTURE_OVERVIEW.kpis, feature_requests: null },
      })
      .mockResolvedValueOnce(SQL_FIXTURE_OVERVIEW)
    vi.spyOn(adminApi, 'featureRequestStats').mockReturnValueOnce(pending)
    render(<MemoryRouter><I18nProvider initialLang="en"><OverviewPage /></I18nProvider></MemoryRouter>)

    expect(await screen.findByText('Loading feature requests…')).toBeInTheDocument()
    expect(screen.getByRole('article', { name: 'Feature requests' })).toHaveTextContent('Loading…')
    expect(screen.getByRole('article', { name: 'User profiles' })).toHaveTextContent('482')
    const refresh = screen.getByRole('button', { name: 'Refresh' })
    expect(refresh).toBeEnabled()
    expect(screen.queryByText('Loading operations overview...')).not.toBeInTheDocument()
    await userEvent.click(refresh)
    const featureCard = within(screen.getByRole('article', { name: 'Feature requests' }))
    expect(await featureCard.findByText('11')).toBeInTheDocument()
    await act(async () => finishLookup({ ...SQL_FIXTURE_FR_STATS, new_this_week: 67 }))
    expect(featureCard.getByText('11')).toBeInTheDocument()
    expect(featureCard.queryByText('67')).not.toBeInTheDocument()
  })

  it('renders clean zero/uninstalled state without leaking migration numbers when feature_requests is null', async () => {
    vi.spyOn(adminApi, 'overviewStats').mockResolvedValue({
      ...SQL_FIXTURE_OVERVIEW,
      alerts: {
        ...SQL_FIXTURE_OVERVIEW.alerts,
        untriaged_feature_requests: 0,
      },
      kpis: {
        ...SQL_FIXTURE_OVERVIEW.kpis,
        feature_requests: null,
      },
    })
    vi.spyOn(adminApi, 'featureRequestStats').mockRejectedValue(
      Object.assign(new Error('Could not find the function'), {
        code: 'PGRST202',
      }),
    )

    render(
      <MemoryRouter>
        <I18nProvider initialLang="en">
          <OverviewPage />
        </I18nProvider>
      </MemoryRouter>,
    )

    await waitFor(() => {
      expect(
        screen.getByText(/Feature requests are not enabled on this system yet/i),
      ).toBeInTheDocument()
    })
    expect(within(screen.getByRole('article', { name: 'Feature requests' })).getAllByText('Unavailable')).toHaveLength(2)
    expect(screen.queryByText(/Migration 0024/i)).toBeNull()
  })
})
