import { useEffect, useState } from 'react'
import '../overview.css'
import { Link } from 'react-router-dom'
import {
  adminApi,
  handleRpcError,
  isFeatureRequestsNotInstalledError,
  type OverviewStats,
} from '../lib/adminRpc'
import {
  fmtDateTime,
  formatFeatureRequestCategory,
  formatFeatureRequestStatus,
  useI18n,
} from '../lib/i18n'
import {
  BarTrendChart,
  CohortHeatmap,
  FunnelChart,
  LineAreaChart,
} from '../ui/Charts'
import { OIcon, type OIconName } from '../ui/Icon'

const TEMPLATE_LABELS: Record<
  string,
  { vi: string; en: string; pastel: string }
> = {
  weight_loss: {
    vi: 'Giảm cân (Quiet Transformer)',
    en: 'Weight Loss (Quiet Transformer)',
    pastel: 'var(--pastel-weight)',
  },
  english_daily: {
    vi: 'Tiếng Anh mỗi ngày (Accountability Squad)',
    en: 'Daily Study (Accountability Squad)',
    pastel: 'var(--pastel-study)',
  },
  travel: {
    vi: 'Chuyến đi (Memory Collectors)',
    en: 'Travel (Memory Collectors)',
    pastel: 'var(--pastel-trip)',
  },
  couple: {
    vi: 'Cặp đôi (Couple Rituals)',
    en: 'Couple (Couple Rituals)',
    pastel: 'var(--pastel-couple)',
  },
  workout_30: {
    vi: 'Tập luyện 30 ngày (Aesthetic Flexer)',
    en: 'Workout 30 (Aesthetic Flexer)',
    pastel: 'var(--pastel-workout)',
  },
  custom: {
    vi: 'Thói quen tối giản (Minimalist Habit)',
    en: 'Custom (Minimalist Habit)',
    pastel: 'var(--pastel-custom)',
  },
}

function MetricCard({ title, value, scope, icon, details }: {
  title: string
  value: string
  scope: string
  icon: OIconName
  details: Array<[string, string]>
}) {
  return (
    <article className="ops-metric" aria-label={title}>
      <div className="ops-metric-heading">
        <h3>{title}</h3>
        <OIcon name={icon} size={18} />
      </div>
      <p className="ops-metric-number">{value}</p>
      <p className="ops-metric-scope">{scope}</p>
      <dl>
        {details.map(([label, detail]) => (
          <div key={label}><dt>{label}</dt><dd>{detail}</dd></div>
        ))}
      </dl>
    </article>
  )
}

type ReportFilters = { days: number; timezone: string }
type Report = { filters: ReportFilters; stats: OverviewStats }
type FeatureLookup = { report: Report } & (
  | { state: 'disabled' | 'unavailable'; metrics?: never }
  | { state: 'ready'; metrics: NonNullable<OverviewStats['kpis']['feature_requests']> }
)

export function OverviewPage() {
  const { lang, t } = useI18n()
  const [filters, setFilters] = useState<ReportFilters>({ days: 30, timezone: 'Asia/Ho_Chi_Minh' })
  const [report, setReport] = useState<Report | null>(null)
  const selectedReport = report?.filters === filters ? report : null
  const stats = selectedReport?.stats
  const [loading, setLoading] = useState<boolean>(true)
  const [error, setError] = useState<{ filters: ReportFilters; message: string } | null>(null)

  const [refreshCount, setRefreshCount] = useState(0)
  const [featureLookup, setFeatureLookup] = useState<FeatureLookup | null>(null)
  const [featureRetry, setFeatureRetry] = useState(0)

  useEffect(() => {
    let current = true
    const loadOverview = async () => {
      setLoading(true)
      setError(null)
      try {
        const snapshot = await adminApi.overviewStats(filters.days, filters.timezone)
        if (current) setReport({ filters, stats: snapshot })
      } catch (err) {
        if (!current) return
        const msg = await handleRpcError(err, 'overview_stats')
        if (current) setError({ filters, message: msg })
      } finally {
        if (current) setLoading(false)
      }
    }

    void loadOverview()
    return () => { current = false }
  }, [filters, refreshCount])

  // Older overview RPCs omit feature metrics. Keep that lookup tied to its snapshot.
  useEffect(() => {
    if (!selectedReport || selectedReport.stats.kpis.feature_requests) return
    let current = true
    const loadFeatureMetrics = async () => {
      try {
        const data = await adminApi.featureRequestStats()
        if (current) setFeatureLookup({
          report: selectedReport,
          state: 'ready',
          metrics: {
            new_7d: data.new_this_week,
            untriaged_count: data.new,
            open_count: data.new + data.under_review + data.planned + data.in_progress,
            shipped_count: data.shipped,
            top_voted: data.top_voted,
          },
        })
      } catch (err) {
        if (current) setFeatureLookup({
          report: selectedReport,
          state: isFeatureRequestsNotInstalledError(err) ? 'disabled' : 'unavailable',
        })
      }
    }
    void loadFeatureMetrics()
    return () => { current = false }
  }, [selectedReport, featureRetry])

  const feature = featureLookup?.report === selectedReport ? featureLookup : null
  const kpis = stats?.kpis
  const frKpis = kpis?.feature_requests ?? feature?.metrics
  const featureState = kpis?.feature_requests ? 'ready' : feature?.state ?? 'loading'
  const alerts = stats && feature?.metrics
    ? { ...stats.alerts, untriaged_feature_requests: feature.metrics.untriaged_count }
    : stats?.alerts
  const topFeatureRequests = frKpis?.top_voted ?? []
  const locale = lang === 'vi' ? 'vi-VN' : 'en-US'
  const number = new Intl.NumberFormat(locale).format
  const percent = new Intl.NumberFormat(locale, { style: 'percent', maximumFractionDigits: 1 })
  const pct = (value: number) => percent.format(value / 100)
  const unavailable = t('Thiếu dữ liệu', 'Unavailable')
  const featurePlaceholder = featureState === 'loading' ? t('Đang tải…', 'Loading…') : unavailable

  const hasUrgent = Boolean(
    alerts &&
      (alerts.open_reports > 0 ||
        alerts.open_blocks > 0 ||
        alerts.untriaged_feature_requests > 0 ||
        alerts.failed_waitlist_emails > 0 ||
        alerts.stuck_storage_purge > 0 ||
        alerts.pending_storage_purge > 0),
  )

  const maxTemplateCount = Math.max(
    1,
    ...(stats?.template_mix.map((m) => m.active_journeys) ?? [1]),
  )

  return (
    <div className="ops-overview">
      <header className="page-header">
        <div>
          <h1 className="page-title">{t('Tổng quan vận hành', 'Operations overview')}</h1>
          {stats?.generated_at && (
            <p className="page-subtitle">
              {t('Dữ liệu lúc', 'Snapshot as of')}{' '}
              <time dateTime={stats.generated_at}>{fmtDateTime(stats.generated_at, lang, stats.timezone)}</time>
            </p>
          )}
        </div>
        <div className="filter-bar">
          <label className="ops-field">
            {t('Múi giờ báo cáo', 'Report timezone')}
            <select
              className="select"
              value={filters.timezone}
              onChange={(e) => setFilters({ ...filters, timezone: e.target.value })}
            >
              <option value="Asia/Ho_Chi_Minh">Asia/Ho_Chi_Minh (GMT+7)</option>
              <option value="UTC">UTC</option>
            </select>
          </label>
          <label className="ops-field">
            {t('Kỳ biểu đồ', 'Trend window')}
            <select
              className="select"
              value={filters.days}
              onChange={(e) => setFilters({ ...filters, days: Number(e.target.value) })}
            >
              <option value={7}>{t('7 ngày qua', 'Last 7 days')}</option>
              <option value={30}>{t('30 ngày qua', 'Last 30 days')}</option>
              <option value={90}>{t('90 ngày qua', 'Last 90 days')}</option>
            </select>
          </label>

          <button
            type="button"
            className="btn"
            onClick={() => setRefreshCount((count) => count + 1)}
            disabled={loading}
          >
            <OIcon name="refresh" size={18} />
            <span>{t('Làm mới', 'Refresh')}</span>
          </button>

          <a
            href="https://dash.cloudflare.com"
            target="_blank"
            rel="noopener noreferrer"
            className="btn"
          >
            <OIcon name="external" size={18} />
            <span>Cloudflare Web Analytics</span>
          </a>
        </div>
      </header>

      {error?.filters === filters && (
        <div className="status-banner error" role="alert">
          <span>
            <strong>{stats
              ? t('Chưa làm mới được báo cáo. Đang hiển thị dữ liệu lần tải gần nhất.', 'Refresh failed. Showing the last successful snapshot.')
              : t(`Chưa tải được báo cáo ${filters.days} ngày (${filters.timezone}).`, `Could not load the ${filters.days}-day report (${filters.timezone}).`)}</strong>
            {' '}{error.message}
          </span>
        </div>
      )}

      {loading && (
        <div className="ops-status" role="status">
          <span>
            {t(
              'Đang tải dữ liệu tổng quan vận hành...',
              'Loading operations overview...',
            )}
          </span>
        </div>
      )}

      {stats && alerts && kpis && (
        <>
          <h2>{t('Cần xử lý', 'Needs attention')}</h2>
          {hasUrgent ? (
            <section
              aria-label={t('Cảnh báo cần xử lý ngay', 'Urgent action items')}
              className="urgent-strip"
            >
              {(alerts.open_reports > 0 || alerts.open_blocks > 0) && (
                <Link
                  to="/moderation?status=open"
                  className={`urgent-item ${
                    alerts.overdue_reports > 0 ||
                    (alerts.earliest_hours_remaining !== null &&
                      alerts.earliest_hours_remaining < 4)
                      ? 'danger'
                      : ''
                  }`}
                >
                  <div
                    style={{ display: 'flex', alignItems: 'center', gap: 10 }}
                  >
                    <OIcon name="warning" size={22} />
                    <div>
                      <div>
                        {t(
                          `${number(alerts.open_reports)} báo cáo mở · ${number(alerts.open_blocks)} lượt chặn`,
                          `${number(alerts.open_reports)} open moderation reports · ${number(alerts.open_blocks)} block signals`,
                        )}
                      </div>
                      <div style={{ fontSize: '0.78rem', fontWeight: 600 }}>
                        {alerts.earliest_hours_remaining !== null && alerts.earliest_hours_remaining < 0
                          ? t(`Quá hạn ${number(-alerts.earliest_hours_remaining)} giờ`, `Overdue by ${number(-alerts.earliest_hours_remaining)}h`)
                          : alerts.earliest_hours_remaining !== null ? t(
                              `SLA gần nhất còn ${alerts.earliest_hours_remaining.toFixed(1)}h`,
                              `Earliest SLA due in ${alerts.earliest_hours_remaining.toFixed(1)}h`,
                            )
                          : t('Cần xử lý trong 24h', '24h SLA window')}
                      </div>
                    </div>
                  </div>
                  <OIcon name="caret-right" size={18} />
                </Link>
              )}

              {alerts.untriaged_feature_requests > 0 && (
                <Link
                  to="/feature-requests?status=new"
                  className="urgent-item"
                >
                  <div
                    style={{ display: 'flex', alignItems: 'center', gap: 10 }}
                  >
                    <OIcon name="bulb" size={22} />
                    <div>
                      <div>
                        {t(
                          `${alerts.untriaged_feature_requests} đề xuất tính năng mới`,
                          `${alerts.untriaged_feature_requests} untriaged feature requests`,
                        )}
                      </div>
                      <div style={{ fontSize: '0.78rem', fontWeight: 600 }}>
                        {t(
                          'Đang chờ phân loại lộ trình',
                          'Awaiting roadmap triage',
                        )}
                      </div>
                    </div>
                  </div>
                  <OIcon name="caret-right" size={18} />
                </Link>
              )}

              {alerts.failed_waitlist_emails > 0 && (
                <Link
                  to="/waitlist?mail_status=failed"
                  className="urgent-item danger"
                >
                  <div
                    style={{ display: 'flex', alignItems: 'center', gap: 10 }}
                  >
                    <OIcon name="email" size={22} />
                    <div>
                      <div>
                        {t(
                          `${alerts.failed_waitlist_emails} email danh sách chờ gửi lỗi`,
                          `${alerts.failed_waitlist_emails} failed waitlist confirmation emails`,
                        )}
                      </div>
                      <div style={{ fontSize: '0.78rem', fontWeight: 600 }}>
                        {t(
                          'Bấm để gửi lại qua Resend',
                          'Click to retry via Resend',
                        )}
                      </div>
                    </div>
                  </div>
                  <OIcon name="caret-right" size={18} />
                </Link>
              )}

              {(alerts.stuck_storage_purge > 0 ||
                alerts.pending_storage_purge > 0) && (
                <Link to="/settings" className="urgent-item">
                  <div
                    style={{ display: 'flex', alignItems: 'center', gap: 10 }}
                  >
                    <OIcon name="trash" size={22} />
                    <div>
                      <div>
                        {t(
                          `${alerts.pending_storage_purge} tệp chờ dọn dẹp Storage`,
                          `${alerts.pending_storage_purge} pending storage purge files`,
                        )}
                      </div>
                      <div style={{ fontSize: '0.78rem', fontWeight: 600 }}>
                        {t(
                          `Bị kẹt: ${alerts.stuck_storage_purge}`,
                          `Stuck retries: ${alerts.stuck_storage_purge}`,
                        )}
                      </div>
                    </div>
                  </div>
                  <OIcon name="caret-right" size={18} />
                </Link>
              )}
            </section>
          ) : <p className="ops-clear">
            {featureState === 'unavailable' || featureState === 'loading'
              ? t('Các hàng đợi khác không có mục cần xử lý.', 'No items need attention in the other queues.')
              : t('Không có mục nào cần xử lý.', 'No items need attention.')}
          </p>}

          <section aria-labelledby="ops-activity">
            <h2 id="ops-activity">{t('Người dùng và hoạt động', 'Audience and activity')}</h2>
            <div className="ops-metric-grid">
              <MetricCard title={t('Hồ sơ người dùng', 'User profiles')} icon="profile"
                value={number(kpis.users.live_profiles)} scope={t('Hồ sơ chưa xóa', 'Current, excluding deleted profiles')}
                details={[
                  [t('Mới hôm nay', 'New today'), number(kpis.users.new_today)],
                  [t('Mới trong 7 ngày', 'New in 7 days'), number(kpis.users.new_7d)],
                  [t('Tài khoản xác thực', 'Auth accounts'), number(kpis.users.total_auth)],
                ]} />
              <MetricCard title={t('Danh sách chờ', 'Waitlist signups')} icon="email"
                value={number(kpis.waitlist.total)} scope={t('Tổng lượt đăng ký', 'All signups to date')}
                details={[
                  [t('Mới trong 7 ngày', 'New in 7 days'), number(kpis.waitlist.new_7d)],
                  [t('Đã có tài khoản', 'With an account'), pct(kpis.waitlist.converted_pct)],
                ]} />
              <MetricCard title={t('Người dùng hoạt động', 'Active users')} icon="activity"
                value={number(kpis.engagement.dau)} scope={t('Trong 24 giờ qua', 'Last 24 hours')}
                details={[
                  [t('Trong 7 ngày', 'Last 7 days'), number(kpis.engagement.wau)],
                  [t('Trong 30 ngày', 'Last 30 days'), number(kpis.engagement.mau)],
                  [t('DAU TB 7 ngày / MAU', '7d avg. DAU / MAU'), pct(kpis.engagement.stickiness_pct)],
                ]} />
              <MetricCard title={t('Lượt check-in', 'Check-ins')} icon="camera"
                value={number(kpis.checkins.today)} scope={t('Hôm nay · hành trình trực tiếp', 'Today · live journeys')}
                details={[
                  [t('Trong 7 ngày', 'Last 7 days'), number(kpis.checkins.last_7d)],
                  [t('Ảnh từ camera · 7 ngày', 'Camera share · 7d'), kpis.checkins.camera_7d + kpis.checkins.library_7d > 0 ? pct(kpis.checkins.camera_pct_7d) : unavailable],
                ]} />
            </div>
          </section>

          <section aria-labelledby="ops-queues">
            <h2 id="ops-queues">{t('Duy trì và vận hành', 'Retention and operations')}</h2>
            <div className="ops-metric-grid ops-metric-grid-three">
              <MetricCard title={t('Người giữ chuỗi', 'People on a streak')} icon="flame"
                value={number(kpis.streaks.streak_3d_plus)} scope={t('Chuỗi hiện tại từ 3 ngày', 'Current streak of at least 3 days')}
                details={[[t('Chuỗi từ 7 ngày', 'At least 7 days'), number(kpis.streaks.streak_7d_plus)]]} />
              <MetricCard title={t('Báo cáo kiểm duyệt', 'Moderation reports')} icon="shield"
                value={number(kpis.moderation.open_reports)} scope={t('Báo cáo đang mở', 'Currently open reports')}
                details={[
                  [t('Lượt chặn đang mở', 'Open block signals'), number(kpis.moderation.open_blocks)],
                  [t('Đạt SLA 24h · 30 ngày', 'Within 24h SLA · 30d'), pct(kpis.moderation.sla_compliance_pct_30d)],
                ]} />
              <MetricCard title={t('Đề xuất tính năng', 'Feature requests')} icon="bulb"
                value={frKpis ? number(frKpis.new_7d) : featurePlaceholder} scope={t('Đề xuất mới trong 7 ngày', 'New in the last 7 days')}
                details={[
                  [t('Chưa phân loại', 'Awaiting triage'), frKpis ? number(frKpis.untriaged_count) : featurePlaceholder],
                ]} />
            </div>
          </section>

          <div className="ops-section-heading">
            <h2>{t('Xu hướng theo ngày', 'Daily trends')}</h2>
            <span>{t(`${stats.days} ngày`, `${stats.days} days`)} · {stats.timezone}</span>
          </div>
          <div className="charts-grid">
            <BarTrendChart data={stats.daily_growth} />
            <LineAreaChart data={stats.daily_habit_pulse} />
          </div>

          <h2>{t('Kích hoạt và giữ chân', 'Activation and retention')}</h2>
          <div className="charts-grid">
            <FunnelChart steps={stats.activation_funnel_7d} />
            <CohortHeatmap cohorts={stats.cohort_retention} />
          </div>

          <h2>{t('Đề xuất và hành trình', 'Requests and journeys')}</h2>
          <div className="charts-grid">
            <div className="card">
              <div className="kpi-top" style={{ marginBottom: 14 }}>
                <div>
                  <h3>
                    {t(
                      'Đề xuất tính năng được bình chọn cao nhất',
                      'Top Voted Feature Requests',
                    )}
                  </h3>
                  <p className="kpi-label">
                    {t(
                      'Tối đa 5 đề xuất đang mở, xếp theo số phiếu.',
                      'Up to five open requests, ranked by votes.',
                    )}
                  </p>
                </div>
                <Link to="/feature-requests" className="btn">
                  <span>{t('Xem tất cả', 'View All')}</span>
                  <OIcon name="caret-right" size={16} />
                </Link>
              </div>

              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                {featureState === 'loading' ? (
                  <p role="status">{t('Đang tải đề xuất…', 'Loading feature requests…')}</p>
                ) : featureState === 'unavailable' ? (
                  <div>
                    <p role="status">{t('Chưa tải được số liệu đề xuất.', 'Feature request data could not be loaded.')}</p>
                    <button type="button" className="btn" onClick={() => {
                      setFeatureLookup(null)
                      setFeatureRetry((count) => count + 1)
                    }}>
                      {t('Thử tải lại đề xuất', 'Retry feature requests')}
                    </button>
                  </div>
                ) : topFeatureRequests.length === 0 ? (
                  <p className="page-subtitle">
                    {featureState === 'disabled'
                      ? t(
                          'Tính năng đề xuất chưa được kích hoạt trên hệ thống.',
                          'Feature requests are not enabled on this system yet.',
                        )
                      : t(
                          'Chưa có đề xuất tính năng nào đang mở.',
                          'No open feature requests yet.',
                        )}
                  </p>
                ) : (
                  topFeatureRequests.map((fr) => (
                    <Link
                      key={fr.id}
                      to={`/feature-requests?id=${encodeURIComponent(fr.id)}`}
                      className="card-subtle"
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 12,
                      }}
                    >
                      <div
                        style={{
                          display: 'flex',
                          alignItems: 'center',
                          gap: 12,
                        }}
                      >
                        <span className="badge badge-primary tabular">
                          {fr.vote_count} {t('phiếu', 'votes')}
                        </span>
                        <div>
                          <div style={{ fontWeight: 700 }}>{fr.title}</div>
                          <div
                            style={{
                              display: 'flex',
                              gap: 6,
                              marginTop: 4,
                              fontSize: '0.75rem',
                            }}
                          >
                            <span className="badge">
                              {formatFeatureRequestCategory(fr.category, lang)}
                            </span>
                            <span className="badge badge-sky">
                              {formatFeatureRequestStatus(fr.status, lang)}
                            </span>
                          </div>
                        </div>
                      </div>
                      <OIcon name="caret-right" size={18} />
                    </Link>
                  ))
                )}
              </div>
            </div>

            <div className="card">
              <div className="kpi-top" style={{ marginBottom: 14 }}>
                <div>
                  <h3>
                    {t(
                      'Hành trình theo mẫu',
                      'Journeys by template',
                    )}
                  </h3>
                  <p className="kpi-label">
                    {t(
                      'Số hành trình đang hoạt động',
                      'Currently active journeys',
                    )}
                  </p>
                </div>
                <Link to="/journeys" className="btn">
                  <span>{t('Chi tiết', 'Details')}</span>
                  <OIcon name="caret-right" size={16} />
                </Link>
              </div>

              <div className="funnel-list">
                {stats.template_mix.map((row) => {
                  const meta = TEMPLATE_LABELS[row.template] ?? {
                    vi: row.template,
                    en: row.template,
                    pastel: 'var(--pastel-study)',
                  }
                  const pct = Math.round(
                    (row.active_journeys / maxTemplateCount) * 100,
                  )
                  return (
                    <div className="funnel-row" key={row.template}>
                      <div style={{ fontWeight: 700, fontSize: '0.84rem' }}>
                        {lang === 'vi' ? meta.vi : meta.en}
                      </div>
                      <div className="funnel-track">
                        <div
                          className="funnel-bar"
                          style={{
                            width: `${pct}%`,
                            background: meta.pastel,
                          }}
                        />
                      </div>
                      <div
                        className="tabular"
                        style={{
                          fontWeight: 700,
                          fontSize: '0.84rem',
                          textAlign: 'right',
                        }}
                      >
                        {row.active_journeys}
                      </div>
                    </div>
                  )
                })}
              </div>
            </div>
          </div>
        </>
      )}
    </div>
  )
}
