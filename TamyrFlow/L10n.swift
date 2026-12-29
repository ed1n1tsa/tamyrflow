import Foundation

/// Centralized keys for `Localizable.strings` (en / ru / kk).
enum L10n {
    private static func tr(_ key: String) -> String {
        LanguageStoreBootstrap.bundle.localizedString(forKey: key, value: key, table: "Localizable")
    }

    static var durationFormatter: DurationFormatter {
        DurationFormatter(
            hours: tr("duration_hours_format"),
            minutes: tr("duration_minutes_format"),
            hoursAndMinutes: tr("duration_hours_minutes_format")
        )
    }

    enum Home {
        static var tagline: String { tr("home_tagline") }
        static var watchConnected: String { tr("home_watch_connected") }
        static var watchDisconnected: String { tr("home_watch_disconnected") }
        static var watchDisconnectedBody: String { tr("home_watch_disconnected_body") }
        static var connectWatch: String { tr("home_connect_watch") }
        static var moreDetails: String { tr("home_more_details") }
        static var syncPrefix: String { tr("home_sync_prefix") }
        static var syncToday: String { tr("home_sync_today") }
        static var mainIndicators: String { tr("home_main_indicators") }
        static var allData: String { tr("home_all_data") }
        static var pulse: String { tr("home_pulse") }
        static var bpm: String { tr("home_bpm") }
        static var oxygen: String { tr("home_oxygen") }
        static var temperature: String { tr("home_temperature") }
        static var pressure: String { tr("home_pressure") }
        static var steps: String { tr("home_steps") }
        static var stepsOf: String { tr("home_steps_of") }
        static var sleep: String { tr("home_sleep") }
        static var sleepToday: String { tr("home_sleep_today") }
        static var sleepDurationFormat: String { tr("home_sleep_duration_format") }
        static var syncRunning: String { tr("home_sync_running") }
        static var syncPartialFormat: String { tr("home_sync_partial_format") }
        static var syncFailedFormat: String { tr("home_sync_failed_format") }
        static var sleepSyncWatch: String { tr("home_sleep_sync_watch") }
        static var activity: String { tr("home_activity") }
        static var periodDay: String { tr("home_period_day") }
        static var periodWeek: String { tr("home_period_week") }
        static var periodMonth: String { tr("home_period_month") }
        static var noData: String { tr("home_no_data") }
        static var statsFromHistory: String { tr("home_stats_from_history") }
        static var noActivityData: String { tr("home_no_activity_data") }
        static var activityTotalFormat: String { tr("home_activity_total_format") }
        static var activityWeekTotalFormat: String { tr("home_activity_week_total_format") }
        static var activityMonthTotalFormat: String { tr("home_activity_month_total_format") }
        static var activityMonthSummaryFormat: String { tr("home_activity_month_summary_format") }
        static var notifications: String { tr("home_notifications") }
        static var watchFallback: String { tr("home_watch_fallback") }
        static var syncAt: String { tr("home_sync_at") }
        static var syncUnknown: String { tr("home_sync_unknown") }
        static var hourlyUnavailable: String { tr("home_hourly_unavailable") }
        static var dayTotalCaption: String { tr("home_day_total_caption") }
        static var totalDay: String { tr("home_total_day") }
        static var totalWeek: String { tr("home_total_week") }
        static var totalMonth: String { tr("home_total_month") }
        static var stepsDetails: String { tr("home_steps_details") }
        static var stepOne: String { tr("home_step_one") }
        static var stepFew: String { tr("home_step_few") }
        static var stepMany: String { tr("home_step_many") }
        static var distanceUnit: String { tr("home_distance_unit") }
        static var calorieUnit: String { tr("home_calorie_unit") }
        static var weekdayMon: String { tr("home_weekday_mon") }
        static var weekdayTue: String { tr("home_weekday_tue") }
        static var weekdayWed: String { tr("home_weekday_wed") }
        static var weekdayThu: String { tr("home_weekday_thu") }
        static var weekdayFri: String { tr("home_weekday_fri") }
        static var weekdaySat: String { tr("home_weekday_sat") }
        static var weekdaySun: String { tr("home_weekday_sun") }
    }

    enum ImportantInfo {
        static var title: String { tr("important_info_title") }
        static var p1: String { tr("important_info_p1") }
        static var p2: String { tr("important_info_p2") }
        static var p3: String { tr("important_info_p3") }
        static var p4: String { tr("important_info_p4") }
        static var p5: String { tr("important_info_p5") }
        static var p6: String { tr("important_info_p6") }
        static var accept: String { tr("important_info_accept") }
        static var next: String { tr("important_info_next") }
    }

    enum Auth {
        static var start: String { tr("auth_start") }
        static var loginTitle: String { tr("auth_login_title") }
        static var registerTitle: String { tr("auth_register_title") }
        static var email: String { tr("auth_email") }
        static var password: String { tr("auth_password") }
        static var noAccount: String { tr("auth_no_account") }
        static var haveAccount: String { tr("auth_have_account") }
        static var forgotPassword: String { tr("auth_forgot_password") }
        static var login: String { tr("auth_login") }
        static var register: String { tr("auth_register") }
        static var termsPrefix: String { tr("auth_terms_prefix") }
        static var privacy: String { tr("auth_privacy") }
        static var termsAnd: String { tr("auth_terms_and") }
        static var terms: String { tr("auth_terms") }
        static var termsSuffix: String { tr("auth_terms_suffix") }
        static var errorGeneric: String { tr("auth_error_generic") }
        static var confirmEmail: String { tr("auth_confirm_email") }
        static var forgotTitle: String { tr("auth_forgot_title") }
        static var forgotHintEmpty: String { tr("auth_forgot_hint_empty") }
        static var forgotHintFormat: String { tr("auth_forgot_hint_format") }
        static var forgotResend: String { tr("auth_forgot_resend") }
        static var forgotSubmit: String { tr("auth_forgot_submit") }
        static var forgotCodeSent: String { tr("auth_forgot_code_sent") }
        static var forgotNeedEmail: String { tr("auth_forgot_need_email") }
        static var newPasswordTitle: String { tr("auth_new_password_title") }
        static var newPassword: String { tr("auth_new_password") }
        static var confirmPassword: String { tr("auth_confirm_password") }
        static var savePassword: String { tr("auth_save_password") }
        static var passwordMismatch: String { tr("auth_password_mismatch") }
        static var mailPopupTitle: String { tr("auth_mail_popup_title") }
        static var mailPopupBody: String { tr("auth_mail_popup_body") }
        static var mailPopupOK: String { tr("auth_mail_popup_ok") }
    }

    enum Tab {
        static var scan: String { tr("tab_scan") }
        static var home: String { tr("tab_home") }
        static var heart: String { tr("tab_heart") }
        static var spo2: String { tr("tab_spo2") }
        static var temp: String { tr("tab_temp") }
        static var vitals: String { tr("tab_vitals") }
        static var ecg: String { tr("tab_ecg") }
        static var micro: String { tr("tab_micro") }
        static var settings: String { tr("tab_settings") }
        static var metrics: String { tr("tab_metrics") }
        static var activity: String { tr("tab_activity") }
        static var goals: String { tr("tab_goals") }
        static var profile: String { tr("tab_profile") }
    }

    enum Placeholder {
        static var activitySub: String { tr("ph_activity_sub") }
        static var goalsSub: String { tr("ph_goals_sub") }
    }

    enum ProfileSetup {
        static var stepFormat: String { tr("ps_step_format") }
        static var back: String { tr("ps_back") }
        static var next: String { tr("ps_next") }
        static var done: String { tr("ps_done") }
        static var cancel: String { tr("ps_cancel") }
        static var sheetDone: String { tr("ps_sheet_done") }
        static var nameTitle: String { tr("ps_name_title") }
        static var nameSub: String { tr("ps_name_sub") }
        static var namePlaceholder: String { tr("ps_name_placeholder") }
        static var sectionProfile: String { tr("ps_section_profile") }
        static var genderTitle: String { tr("ps_gender_title") }
        static var genderSub: String { tr("ps_gender_sub") }
        static var genderMale: String { tr("ps_gender_male") }
        static var genderFemale: String { tr("ps_gender_female") }
        static var genderUnspecified: String { tr("ps_gender_unspecified") }
        static var ageTitle: String { tr("ps_age_title") }
        static var ageSub: String { tr("ps_age_sub") }
        static var ageSheetTitle: String { tr("ps_age_sheet_title") }
        static var ageYearsFormat: String { tr("ps_age_years_format") }
        static var yearsUnit: String { tr("ps_years_unit") }
        static var heightTitle: String { tr("ps_height_title") }
        static var heightSub: String { tr("ps_height_sub") }
        static var weightTitle: String { tr("ps_weight_title") }
        static var weightSub: String { tr("ps_weight_sub") }
        static var cmUnit: String { tr("ps_cm") }
        static var kgUnit: String { tr("ps_kg") }
    }

    enum Profile {
        static var title: String { tr("prof_title") }
        static var subtitle: String { tr("prof_subtitle") }
        static var edit: String { tr("prof_edit") }
        static var gender: String { tr("prof_gender") }
        static var age: String { tr("prof_age") }
        static var height: String { tr("prof_height") }
        static var weight: String { tr("prof_weight") }
        static var genderUnspecifiedShort: String { tr("prof_gender_unspecified_short") }
        static var goalsTitle: String { tr("prof_goals_title") }
        static var goalsEmpty: String { tr("prof_goals_empty") }
        static func goalsSummary(done: Int, total: Int) -> String {
            String(format: tr("goals_summary_format"), done, total)
        }
        static var myWatch: String { tr("prof_my_watch") }
        static var connected: String { tr("prof_connected") }
        static var disconnected: String { tr("prof_disconnected") }
        static var lastSyncNever: String { tr("prof_last_sync_never") }
        static func lastSync(_ value: String) -> String {
            String(format: tr("prof_last_sync_format"), value)
        }
        static var menuPersonal: String { tr("prof_menu_personal") }
        static var menuPersonalSub: String { tr("prof_menu_personal_sub") }
        static var menuMetrics: String { tr("prof_menu_metrics") }
        static var menuMetricsSub: String { tr("prof_menu_metrics_sub") }
        static var menuGoals: String { tr("prof_menu_goals") }
        static var menuGoalsSub: String { tr("prof_menu_goals_sub") }
        static var menuSettings: String { tr("prof_menu_settings") }
        static var menuSettingsSub: String { tr("prof_menu_settings_sub") }
        static var menuAppleHealth: String { tr("prof_menu_apple_health") }
        static var menuAppleHealthSub: String { tr("prof_menu_apple_health_sub") }
        static var menuPrivacy: String { tr("prof_menu_privacy") }
        static var menuPrivacySub: String { tr("prof_menu_privacy_sub") }
        static var menuSupport: String { tr("prof_menu_support") }
        static var menuSupportSub: String { tr("prof_menu_support_sub") }
        static var menuTerms: String { tr("prof_menu_terms") }
        static var menuTermsSub: String { tr("prof_menu_terms_sub") }
        static var menuPolicy: String { tr("prof_menu_policy") }
        static var menuPolicySub: String { tr("prof_menu_policy_sub") }
        static var menuAbout: String { tr("prof_menu_about") }
        static var menuAboutSub: String { tr("prof_menu_about_sub") }
        static var logout: String { tr("prof_logout") }
        static var deleteAccount: String { tr("prof_delete") }
        static var logoutConfirmTitle: String { tr("prof_logout_title") }
        static var logoutConfirmBody: String { tr("prof_logout_body") }
        static var deleteConfirmTitle: String { tr("prof_delete_title") }
        static var deleteConfirmBody: String { tr("prof_delete_body") }
        static var deleteConfirmAction: String { tr("prof_delete_action") }
        static var cancel: String { tr("prof_cancel") }
        static var stubTitle: String { tr("prof_stub_title") }
        static var stubBody: String { tr("prof_stub_body") }
    }

    enum EditProfile {
        static var title: String { tr("edit_title") }
        static var subtitle: String { tr("edit_subtitle") }
        static var photoTitle: String { tr("edit_photo_title") }
        static var photoSub: String { tr("edit_photo_sub") }
        static var photoError: String { tr("edit_photo_error") }
        static var nameLabel: String { tr("edit_name_label") }
        static var save: String { tr("edit_save") }
        static var cancel: String { tr("edit_cancel") }
        static var successTitle: String { tr("edit_success_title") }
        static var successBody: String { tr("edit_success_body") }
        static var successOK: String { tr("edit_success_ok") }
    }

    enum PersonalData {
        static var title: String { tr("pdata_title") }
        static var subtitle: String { tr("pdata_subtitle") }
        static var emailLabel: String { tr("pdata_email") }
    }

    enum Dashboard {
        static var title: String { tr("dash_title") }
        static var battery: String { tr("dash_battery") }
        static var charge: String { tr("dash_charge") }
        static var device: String { tr("dash_device") }
        static var sdk: String { tr("dash_sdk") }
        static var sdkOk: String { tr("dash_sdk_ok") }
        static var sdkWait: String { tr("dash_sdk_wait") }
        static var liveTraces: String { tr("dash_live_traces") }
        static var liveSub: String { tr("dash_live_sub") }
        static var heartRate: String { tr("dash_hr") }
        static var spo2: String { tr("dash_spo2") }
        static var syncProgress: String { tr("dash_sync") }
        static var syncSub: String { tr("dash_sync_sub") }
        static var progressPct: String { tr("dash_progress_pct") }
        static var deviceCard: String { tr("dash_device_card") }
        static var name: String { tr("dash_name") }
        static var status: String { tr("dash_status") }
        static var actions: String { tr("dash_actions") }
        static var actionsSub: String { tr("dash_actions_sub") }
        static var readBattery: String { tr("dash_read_battery") }
        static var syncTime: String { tr("dash_sync_time") }
        static var readDaily: String { tr("dash_read_daily") }
        static var pipeline: String { tr("dash_pipeline") }
        static var pipelineSub: String { tr("dash_pipeline_sub") }
        static var manualOk: String { tr("dash_manual_ok") }
        static var busy: String { tr("dash_busy") }
        static var capsTitle: String { tr("dash_caps_title") }
        static var capsSub: String { tr("dash_caps_sub") }
        static var capsBody: String { tr("dash_caps_body") }
    }

    enum Scan {
        static var title: String { tr("scan_title") }
        static var bluetooth: String { tr("scan_bluetooth") }
        static var sdk: String { tr("scan_sdk") }
        static var sdkReady: String { tr("scan_sdk_ready") }
        static var sdkInit: String { tr("scan_sdk_init") }
        static var btOn: String { tr("scan_bt_on") }
        static var btOff: String { tr("scan_bt_off") }
        static var connection: String { tr("scan_connection") }
        static var connectionHint: String { tr("scan_connection_hint") }
        static var startScan: String { tr("scan_start") }
        static var stop: String { tr("scan_stop") }
        static var refresh: String { tr("scan_refresh") }
        static var appSettings: String { tr("scan_app_settings") }
        static var xpcHint: String { tr("scan_xpc_hint") }
        static var devices: String { tr("scan_devices") }
        static var noDevices: String { tr("scan_no_devices") }
        static var connect: String { tr("scan_connect") }
        static var disconnect: String { tr("scan_disconnect") }
        static var unknownAddr: String { tr("scan_unknown_addr") }
        static var scanningTitle: String { tr("scan_scanning_title") }
        static var scanningHint: String { tr("scan_scanning_hint") }
    }

    enum Heart {
        static var title: String { tr("heart_title") }
        static var currentLabel: String { tr("heart_current") }
        static var liveChart: String { tr("heart_live_chart") }
        static var bpmTime: String { tr("heart_bpm_time") }
        static var manual: String { tr("heart_manual") }
        static var manualSub: String { tr("heart_manual_sub") }
    }

    enum Oxygen {
        static var title: String { tr("oxygen_title") }
        static var liveChart: String { tr("oxygen_live_chart") }
        static var o2Title: String { tr("oxygen_chart_title") }
        static var manual: String { tr("oxygen_manual") }
        static var manualSub: String { tr("oxygen_manual_sub") }
    }

    enum Temp {
        static var title: String { tr("temp_title") }
        static var body: String { tr("temp_body") }
        static var skin: String { tr("temp_skin") }
        static var trend: String { tr("temp_trend") }
        static func trendSub(progress: Int) -> String {
            // Avoid `String(format:)` type mismatches if a locale string ever uses the wrong specifier (e.g. `%.1f` with Int).
            var s = tr("temp_trend_sub_fmt")
            s = s.replacingOccurrences(of: "%d", with: "\(progress)")
            s = s.replacingOccurrences(of: "%%", with: "%")
            return s
        }
        static var celsius: String { tr("temp_c") }
        static var manual: String { tr("temp_manual") }
        static var manualSub: String { tr("temp_manual_sub") }
        static var notSupported: String { tr("temp_not_supported") }
        static var notSupportedSub: String { tr("temp_not_supported_sub") }
    }

    enum ECG {
        static var title: String { tr("ecg_title") }
        static var supported: String { tr("ecg_supported") }
        static var supportedSub: String { tr("ecg_supported_sub") }
        static var notAvail: String { tr("ecg_not_avail") }
        static var notAvailSub: String { tr("ecg_not_avail_sub") }
        static var progress: String { tr("ecg_progress") }
        static var samples: String { tr("ecg_samples") }
        static var curve: String { tr("ecg_curve") }
        static var progressPct: String { tr("ecg_progress_pct") }
        static var controls: String { tr("ecg_controls") }
        static var controlsSub: String { tr("ecg_controls_sub") }
        static var start: String { tr("ecg_start") }
        static var waveTitle: String { tr("ecg_wave_title") }
        static var waveSubIdle: String { tr("ecg_wave_sub_idle") }
        static var waveSubLive: String { tr("ecg_wave_sub_live") }
        static var waveFrozen: String { tr("ecg_wave_frozen") }
        static var waveWaiting: String { tr("ecg_wave_waiting") }
    }

    enum Micro {
        static var title: String { tr("micro_title") }
        static var check: String { tr("micro_check") }
        static var checkOkSub: String { tr("micro_check_ok") }
        static var checkNoSub: String { tr("micro_check_no") }
        static var progressLabel: String { tr("micro_progress") }
        static var chart: String { tr("micro_chart") }
        static var chartSub: String { tr("micro_chart_sub") }
        static var completion: String { tr("micro_completion") }
        static var run: String { tr("micro_run") }
        static var runSub: String { tr("micro_run_sub") }
        static var last: String { tr("micro_last") }
        static var lastSubNone: String { tr("micro_last_none") }
        static var lastSubOk: String { tr("micro_last_ok") }
        static var metricStress: String { tr("micro_metric_stress") }
        static var metricTemp: String { tr("micro_metric_temp") }
        static var unitMmHg: String { tr("micro_unit_mmhg") }
    }

    enum Settings {
        static var title: String { tr("settings_title") }
        static var profile: String { tr("settings_profile") }
        static var profileSub: String { tr("settings_profile_sub") }
        static var height: String { tr("settings_height") }
        static var weight: String { tr("settings_weight") }
        static var age: String { tr("settings_age") }
        static var sex: String { tr("settings_sex") }
        static var female: String { tr("settings_female") }
        static var male: String { tr("settings_male") }
        static var targetSteps: String { tr("settings_steps") }
        static var syncPersonal: String { tr("settings_sync_personal") }
        static var devicePrefs: String { tr("settings_device_prefs") }
        static var devicePrefsSub: String { tr("settings_device_prefs_sub") }
        static var metric: String { tr("settings_metric") }
        static var time24: String { tr("settings_24h") }
        static var autoHr: String { tr("settings_auto_hr") }
        static var autoHrHint: String { tr("settings_auto_hr_hint") }
        static var autoTemp: String { tr("settings_auto_temp") }
        static var applyToggles: String { tr("settings_apply") }
        static var timeCard: String { tr("settings_time_card") }
        static var timeCardSub: String { tr("settings_time_sub") }
        static var syncTimeBand: String { tr("settings_sync_time_band") }
        static var languageSection: String { tr("settings_language_section") }
        static var languageSaved: String { tr("settings_language_saved") }
        static var togglesApplied: String { tr("settings_toggles_applied") }
        static var timeSynced: String { tr("settings_time_synced") }
        static var appleHealthSection: String { tr("settings_apple_health_section") }
        static var appleHealthRow: String { tr("settings_apple_health_row") }
        static var appleHealthRowSub: String { tr("settings_apple_health_row_sub") }
    }

    #if DEBUG || TAMYRFLOW_BETA
    enum SleepScreen {
        static var title: String { tr("sleep_screen_title") }
        static var back: String { tr("sleep_screen_back") }
        static var previousDay: String { tr("sleep_screen_previous_day") }
        static var nextDay: String { tr("sleep_screen_next_day") }
        static var pickDate: String { tr("sleep_screen_pick_date") }
        static var done: String { tr("sleep_screen_done") }
        static var duration: String { tr("sleep_screen_duration") }
        static var fallAsleep: String { tr("sleep_screen_fall_asleep") }
        static var wake: String { tr("sleep_screen_wake") }
        static var deep: String { tr("sleep_screen_deep") }
        static var light: String { tr("sleep_screen_light") }
        static var rem: String { tr("sleep_screen_rem") }
        static var awake: String { tr("sleep_screen_awake") }
        static var insomnia: String { tr("sleep_screen_insomnia") }
        static var awakenings: String { tr("sleep_screen_awakenings") }
        static var stages: String { tr("sleep_screen_stages") }
        static var chart: String { tr("sleep_screen_chart") }
        static var chartHint: String { tr("sleep_screen_chart_hint") }
        static var distribution: String { tr("sleep_screen_distribution") }
        static var distributionNote: String { tr("sleep_screen_distribution_note") }
        static var noValue: String { tr("sleep_screen_no_value") }
        static var emptyTitle: String { tr("sleep_screen_empty_title") }
        static var emptyBody: String { tr("sleep_screen_empty_body") }
        static var refresh: String { tr("sleep_screen_refresh") }
        static var refreshing: String { tr("sleep_screen_refreshing") }
        static var neverUpdated: String { tr("sleep_screen_never_updated") }
        static var updatedToday: String { tr("sleep_screen_updated_today") }
        static var updatedYesterday: String { tr("sleep_screen_updated_yesterday") }
        static var updatedOn: String { tr("sleep_screen_updated_on") }
        static var refreshFailed: String { tr("sleep_screen_refresh_failed") }
        static var session: String { tr("sleep_screen_session") }

        static func stage(_ stage: SleepStage) -> String {
            switch stage {
            case .awake: return awake
            case .insomnia: return insomnia
            case .rem: return rem
            case .light: return light
            case .deep: return deep
            }
        }
    }

    #if TAMYRFLOW_BETA
    enum Nav {
        static var acceptTerms: String { tr("nav_accept_terms") }
        static var back: String { tr("nav_back") }
        static var cancel: String { tr("nav_cancel") }
        static var cancelMeasurement: String { tr("nav_cancel_measurement") }
        static var cancelRecovery: String { tr("nav_cancel_recovery") }
        static var cancelRecoveryTitle: String { tr("nav_cancel_recovery_title") }
        static var close: String { tr("nav_close") }
        static var codeExpired: String { tr("nav_code_expired") }
        static var codePlaceholder: String { tr("nav_code_placeholder") }
        static var collapse: String { tr("nav_collapse") }
        static var continueAction: String { tr("nav_continue_action") }
        static var deleteGoalTitle: String { tr("nav_delete_goal_title") }
        static var discard: String { tr("nav_discard") }
        static var done: String { tr("nav_done") }
        static var expandChart: String { tr("nav_expand_chart") }
        static var hidePassword: String { tr("nav_hide_password") }
        static var keepEditing: String { tr("nav_keep_editing") }
        static var keepMeasuring: String { tr("nav_keep_measuring") }
        static var leaveMeasurementBody: String { tr("nav_leave_measurement_body") }
        static var leaveMeasurementTitle: String { tr("nav_leave_measurement_title") }
        static var more: String { tr("nav_more") }
        static var networkError: String { tr("nav_network_error") }
        static var notificationsSub: String { tr("nav_notifications_sub") }
        static var passwordHint: String { tr("nav_password_hint") }
        static var passwordSaved: String { tr("nav_password_saved") }
        static var profileErrorBody: String { tr("nav_profile_error_body") }
        static var profileErrorTitle: String { tr("nav_profile_error_title") }
        static var recoveryEmailHint: String { tr("nav_recovery_email_hint") }
        static var retry: String { tr("nav_retry") }
        static var save: String { tr("nav_save") }
        static var searchAgain: String { tr("nav_search_again") }
        static var searchHelp: String { tr("nav_search_help") }
        static var secondsFormat: String { tr("nav_seconds_format") }
        static var sendCode: String { tr("nav_send_code") }
        static var showPassword: String { tr("nav_show_password") }
        static var stopAndLeave: String { tr("nav_stop_and_leave") }
        static var tooManyRequests: String { tr("nav_too_many_requests") }
        static var unsavedBody: String { tr("nav_unsaved_body") }
        static var unsavedTitle: String { tr("nav_unsaved_title") }
        static var watchBusy: String { tr("nav_watch_busy") }
    }
    #endif

    #if TAMYRFLOW_BETA
    enum Monitoring {
        static var section: String { tr("monitoring_section") }
        static var intro: String { tr("monitoring_intro") }
        static var notConnected: String { tr("monitoring_not_connected") }
        static var notRead: String { tr("monitoring_not_read") }
        static var notConfirmed: String { tr("monitoring_not_confirmed") }
        static var interval: String { tr("monitoring_interval") }
        static var minutesFormat: String { tr("monitoring_minutes_format") }
        static var wear: String { tr("monitoring_wear") }

        static func title(_ metric: WatchMonitoringService.Metric) -> String {
            switch metric {
            case .heartRate: return tr("monitoring_heart_rate")
            case .temperature: return tr("monitoring_temperature")
            case .bloodOxygen: return tr("monitoring_oxygen")
            case .bloodPressure: return tr("monitoring_pressure")
            }
        }

        static func state(_ state: WatchMonitoringLogic.SwitchState) -> String {
            switch state {
            case .enabled: return tr("monitoring_state_on")
            case .disabled: return tr("monitoring_state_off")
            case .unsupported: return tr("monitoring_state_unsupported")
            case .unknown, .timeout: return tr("monitoring_state_unknown")
            }
        }
    }
    #endif

    #if TAMYRFLOW_BETA
    enum MetricDetail {
        static var percent: String { tr("metric_unit_percent") }
        static var pickDate: String { tr("metric_pick_date") }
        static var noMeasurements: String { tr("metric_no_measurements") }
        static var backToLatest: String { tr("metric_back_to_latest") }
        static var atTime: String { tr("metric_at_time") }
        static var dayAverage: String { tr("metric_day_average") }
        static var dayTotal: String { tr("metric_day_total") }
        static var seeAll: String { tr("metric_see_all") }
        static var done: String { tr("metric_done") }
        static var systolic: String { tr("metric_systolic") }
        static var diastolic: String { tr("metric_diastolic") }
        static var stepsTotal: String { tr("metric_steps_total") }
        static var stepsDayAverage: String { tr("metric_steps_day_average") }
        static var stepsDayMaximum: String { tr("metric_steps_day_maximum") }
        static var stepsHourAverage: String { tr("metric_steps_hour_average") }
        static var stepsHourMaximum: String { tr("metric_steps_hour_maximum") }
        static var stepsGoal: String { tr("metric_steps_goal") }
        static var measureSpo2: String { tr("metric_measure_spo2") }
        static var historyTitle: String { tr("metric_history_title") }
        static var weekAverage: String { tr("metric_week_average") }
        static var monthAverage: String { tr("metric_month_average") }
    }

    enum HRV {
        static var title: String { tr("hrv_title") }
        static var unit: String { tr("hrv_unit") }
        static var msFormat: String { tr("hrv_ms_format") }
        static var emptyHint: String { tr("hrv_empty_hint") }
        static var emptyPeriod: String { tr("hrv_empty_period") }
        static var periodAverage: String { tr("hrv_period_average") }
        static var changeFormat: String { tr("hrv_change_format") }
        static var chartHint: String { tr("hrv_chart_hint") }
        static var dailyHint: String { tr("hrv_daily_hint") }
        static var dayAverageFormat: String { tr("hrv_day_average_format") }
        static var previous: String { tr("hrv_previous") }
        static var next: String { tr("hrv_next") }
        static var average: String { tr("hrv_average") }
        static var minimum: String { tr("hrv_minimum") }
        static var maximum: String { tr("hrv_maximum") }
        static var count: String { tr("hrv_count") }
        static var dayAverage: String { tr("hrv_day_average") }
        static var nightAverage: String { tr("hrv_night_average") }
        static var aboutTitle: String { tr("hrv_about_title") }
        static var aboutBody: String { tr("hrv_about_body") }
        static var monitoring: String { tr("hrv_monitoring") }
    }
    #endif

    #if TAMYRFLOW_BETA
    enum HRVDiag {
        static var title: String { tr("hrv_diag_title") }
        static var entrySub: String { tr("hrv_diag_entry_sub") }
        static var intro: String { tr("hrv_diag_intro") }
        static var noDevice: String { tr("hrv_diag_no_device") }
        static var readFailed: String { tr("hrv_diag_read_failed") }
        static var offline: String { tr("hrv_diag_offline") }
        static var support: String { tr("hrv_diag_support") }
        static var supported: String { tr("hrv_diag_supported") }
        static var unsupported: String { tr("hrv_diag_unsupported") }
        static var unknown: String { tr("hrv_diag_unknown") }
        static var none: String { tr("hrv_diag_none") }
        static var hrvSwitch: String { tr("hrv_diag_hrv_switch") }
        static var dayCountFormat: String { tr("hrv_diag_day_count_format") }
        static var last: String { tr("hrv_diag_last") }
        static var lastTime: String { tr("hrv_diag_last_time") }
        static var minimum: String { tr("hrv_diag_minimum") }
        static var maximum: String { tr("hrv_diag_maximum") }
        static var average: String { tr("hrv_diag_average") }
        static var interval: String { tr("hrv_diag_interval") }
        static var daytime: String { tr("hrv_diag_daytime") }
        static var nighttime: String { tr("hrv_diag_nighttime") }
        static var msFormat: String { tr("hrv_diag_ms_format") }
        static var metricNote: String { tr("hrv_diag_metric_note") }
        static var stress: String { tr("hrv_diag_stress") }
        static var stressSwitch: String { tr("hrv_diag_stress_switch") }
        static var stressRecords: String { tr("hrv_diag_stress_records") }
        static var stressCountFormat: String { tr("hrv_diag_stress_count_format") }
        static var refresh: String { tr("hrv_diag_refresh") }
        static var readAtFormat: String { tr("hrv_diag_read_at_format") }
    }
    #endif

    enum BetaTest {
        static var section: String { tr("beta_test_section") }
        static var share: String { tr("beta_test_share") }
        static var shareSub: String { tr("beta_test_share_sub") }
        static var bleReport: String { tr("beta_test_ble_report") }
        static var bleReportSub: String { tr("beta_test_ble_report_sub") }
        static var fullSync: String { tr("beta_full_sync") }
        static var fullSyncSub: String { tr("beta_full_sync_sub") }
        static var fullSyncRunning: String { tr("beta_full_sync_running") }
        static var fullSyncComplete: String { tr("beta_full_sync_complete") }
        static var fullSyncPartial: String { tr("beta_full_sync_partial") }
        static var fullSyncTimeout: String { tr("beta_full_sync_timeout") }
        static var fullSyncFailed: String { tr("beta_full_sync_failed") }
        static var autoSync: String { tr("beta_auto_sync") }
        static var autoSyncSub: String { tr("beta_auto_sync_sub") }
        static var autoSyncPaused: String { tr("beta_auto_sync_paused") }
        static var manualStore: String { tr("beta_manual_store") }
        static var manualStoreSub: String { tr("beta_manual_store_sub") }
        static var manualStoreFoundFormat: String { tr("beta_manual_store_found_format") }
    }
    #endif

    enum AppleHealth {
        static var title: String { tr("apple_health_title") }
        static var brandTitle: String { tr("apple_health_brand_title") }
        static var brandSubtitle: String { tr("apple_health_brand_sub") }
        static var intro: String { tr("apple_health_intro") }
        static var available: String { tr("apple_health_available") }
        static var unavailable: String { tr("apple_health_unavailable") }
        static var dataSection: String { tr("apple_health_data_section") }
        static var manageSection: String { tr("apple_health_manage_section") }
        static var heartRate: String { tr("apple_health_hr") }
        static var heartRateDetail: String { tr("apple_health_hr_detail") }
        static var sleep: String { tr("apple_health_sleep") }
        static var sleepDetail: String { tr("apple_health_sleep_detail") }
        static var writeAuthorized: String { tr("apple_health_write_authorized") }
        static var writeDenied: String { tr("apple_health_write_denied") }
        static var writeNotDetermined: String { tr("apple_health_write_not_determined") }
        static var readManagedInHealth: String { tr("apple_health_read_managed") }
        static var connectButton: String { tr("apple_health_connect") }
        static var openSettingsButton: String { tr("apple_health_open_settings") }
        static var manageHint: String { tr("apple_health_manage_hint") }
        static var connectDone: String { tr("apple_health_connect_done") }
        static var connectDenied: String { tr("apple_health_connect_denied") }
        static var connectFailed: String { tr("apple_health_connect_failed") }
        static var disclaimerTitle: String { tr("apple_health_disclaimer_title") }
        static var disclaimerBody: String { tr("apple_health_disclaimer_body") }
    }

    enum Notifications {
        static var title: String { tr("notif_title") }
        static var emptyTitle: String { tr("notif_empty_title") }
        static var emptyBody: String { tr("notif_empty_body") }
        static var markAllRead: String { tr("notif_mark_all") }
        static var clearAll: String { tr("notif_clear_all") }
        static var welcomeTitle: String { tr("notif_welcome_title") }
        static var welcomeBody: String { tr("notif_welcome_body") }
        static var watchConnectedTitle: String { tr("notif_watch_on_title") }
        static var watchConnectedBody: String { tr("notif_watch_on_body") }
        static var watchDisconnectedTitle: String { tr("notif_watch_off_title") }
        static var watchDisconnectedBody: String { tr("notif_watch_off_body") }
        static var syncTitle: String { tr("notif_sync_title") }
        static var syncBody: String { tr("notif_sync_body") }
        static var measureTitle: String { tr("notif_measure_title") }
        static var measureBody: String { tr("notif_measure_body") }
        static var goalTitle: String { tr("notif_goal_title") }
        static var goalBody: String { tr("notif_goal_body") }
    }

    enum Support {
        static var title: String { tr("support_title") }
        static var subtitle: String { tr("support_subtitle") }
        static var emailTitle: String { tr("support_email_title") }
        static var faqTitle: String { tr("support_faq_title") }
        static var faq1Title: String { tr("support_faq1_title") }
        static var faq1Body: String { tr("support_faq1_body") }
        static var faq2Title: String { tr("support_faq2_title") }
        static var faq2Body: String { tr("support_faq2_body") }
        static var faq3Title: String { tr("support_faq3_title") }
        static var faq3Body: String { tr("support_faq3_body") }
    }

    enum Legal {
        static var terms1: String { tr("legal_terms_1") }
        static var terms2: String { tr("legal_terms_2") }
        static var terms3: String { tr("legal_terms_3") }
        static var terms4: String { tr("legal_terms_4") }
        static var policy1: String { tr("legal_policy_1") }
        static var policy2: String { tr("legal_policy_2") }
        static var policy3: String { tr("legal_policy_3") }
        static var policy4: String { tr("legal_policy_4") }
        static var controls1: String { tr("legal_controls_1") }
        static var controls2: String { tr("legal_controls_2") }
        static var controls3: String { tr("legal_controls_3") }
    }

    enum State {
        static var idle: String { tr("state_idle") }
        static var starting: String { tr("state_starting") }
        static var measuring: String { tr("state_measuring") }
        static var notWorn: String { tr("state_not_worn") }
        static var deviceBusy: String { tr("state_device_busy") }
        static var finished: String { tr("state_finished") }
        static var done: String { tr("state_done") }
        static var unsupported: String { tr("state_unsupported") }
        static var calibrating: String { tr("state_calibrating") }
        static var calibDone: String { tr("state_calib_done") }
        static var invalid: String { tr("state_invalid") }
        static var preparing: String { tr("state_preparing") }
        static var recording: String { tr("state_recording") }
        static var leadOff: String { tr("state_lead_off") }
        static var busy: String { tr("state_busy") }
        static var stopped: String { tr("state_stopped") }
        static var failed: String { tr("state_failed") }
        static var complete: String { tr("state_complete") }
        static var noFunc: String { tr("state_no_func") }
    }

    enum Chart {
        static var emptyHint: String { tr("chart_empty_hint") }
    }

    enum Err {
        static var veepooUnavailable: String { tr("err_veepoo_unavailable") }
        static var deviceNotConnected: String { tr("err_not_connected") }
        static var dailyBusy: String { tr("err_daily_busy") }
        static var opBusy: String { tr("err_op_busy") }
        static var ecgUnsupported: String { tr("err_ecg_unsupported") }
        static var tempUnsupported: String { tr("err_temp_unsupported") }
        static var microUnsupported: String { tr("err_micro_unsupported") }
        static var syncTime: String { tr("err_sync_time") }
        static var syncPersonal: String { tr("err_sync_personal") }
        static var settingFailed: String { tr("err_setting_failed") }
        static var settingMap: String { tr("err_setting_map") }
        static var settingState: String { tr("err_setting_state") }
        static var readBattery: String { tr("err_read_battery") }
        static var btPermission: String { tr("err_bt_permission") }
        static var btPermissionDetail: String { tr("err_bt_permission_detail") }
        static var btOff: String { tr("err_bt_off") }
        static var btUnsupported: String { tr("err_bt_unsupported") }
        static var btScan: String { tr("err_bt_scan") }
        static var measurementTimeout: String { tr("err_measurement_timeout") }
    }

    enum ConnBar {
        static var noDevice: String { tr("conn_bar_no_device") }
        static var sdkInit: String { tr("conn_bar_sdk_init") }
        static var btOff: String { tr("conn_bar_bt_off") }
        static var notLinked: String { tr("conn_bar_not_linked") }
        static var phoneBtOn: String { tr("conn_bar_phone_bt_on") }
        static var phoneBtOff: String { tr("conn_bar_phone_bt_off") }
        static var btWarming: String { tr("conn_bar_bt_warming") }
    }

    enum Measure {
        static func title(_ kind: MeasurementKind) -> String {
            String(localized: String.LocalizationValue(kind.titleKey))
        }

        static var hint: String { tr("measure_hint") }
        static var close: String { tr("measure_close") }
    }

    enum Vitals {
        static var title: String { tr("vitals_title") }
        static var bpCard: String { tr("vitals_bp_card") }
        static var bpSub: String { tr("vitals_bp_sub") }
        static var glucoseCard: String { tr("vitals_glucose_card") }
        static var glucoseSub: String { tr("vitals_glucose_sub") }
        static var lastReading: String { tr("vitals_last") }
        static var mmol: String { tr("vitals_mmol") }
    }

    enum Hub {
        static var section: String { tr("hub_section") }
        static var sectionSub: String { tr("hub_section_sub") }
        static var steps: String { tr("hub_steps") }
        static var sleep: String { tr("hub_sleep") }
        static var sleepSub: String { tr("hub_sleep_sub") }
        static var vitals: String { tr("hub_vitals") }
        static var vitalsSub: String { tr("hub_vitals_sub") }
    }

    enum Link {
        static var bluetoothOff: String { tr("link_bluetooth_off") }
        static var unbound: String { tr("link_unbound") }
        static var searching: String { tr("link_searching") }
        static var connecting: String { tr("link_connecting") }
        static var authorizing: String { tr("link_authorizing") }
        static var connected: String { tr("link_connected") }
        static var recovering: String { tr("link_recovering") }
        static var userDisconnected: String { tr("link_user_disconnected") }
        static var failed: String { tr("link_failed") }
    }

    enum Conn {
        static var disconnected: String { tr("conn_disconnected") }
        static var connecting: String { tr("conn_connecting") }
        static var connected: String { tr("conn_connected") }
        static var verified: String { tr("conn_verified") }
        static var failed: String { tr("conn_failed") }
        static var timeout: String { tr("conn_timeout") }
    }

    enum Op {
        static var idle: String { tr("op_idle") }
        static var readingDaily: String { tr("op_reading_daily") }
        static var heart: String { tr("op_heart") }
        static var oxygen: String { tr("op_oxygen") }
        static var temperature: String { tr("op_temperature") }
        static var ecg: String { tr("op_ecg") }
        static var micro: String { tr("op_micro") }
        static var bloodPressure: String { tr("op_bp") }
        static var bloodGlucose: String { tr("op_glucose") }
        static var readingSteps: String { tr("op_steps") }
        static var readingSleep: String { tr("op_sleep") }
    }

    static var btnStart: String { tr("btn_start") }
    static var btnStop: String { tr("btn_stop") }

    enum Battery {
        static var charging: String { tr("bat_charging") }
        static var full: String { tr("bat_full") }
        static var normal: String { tr("bat_normal") }
    }

    enum Activity {
        static var screenTitle: String { tr("act_screen_title") }
        static var subtitleEmpty: String { tr("act_subtitle_empty") }
        static var subtitleFilled: String { tr("act_subtitle_filled") }
        static var emptyTitle: String { tr("act_empty_title") }
        static var emptySub: String { tr("act_empty_sub") }
        static var addFirst: String { tr("act_add_first") }
        static var addTitle: String { tr("act_add_title") }
        static var addCTA: String { tr("act_add_cta") }
        static var continueCTA: String { tr("act_continue") }
        static var pickDate: String { tr("act_pick_date") }
        static var trackableTitle: String { tr("act_trackable_title") }
        static var trackableSub: String { tr("act_trackable_sub") }
        static var trackWorkouts: String { tr("act_track_workouts") }
        static var trackWorkoutsSub: String { tr("act_track_workouts_sub") }
        static var trackCalories: String { tr("act_track_calories") }
        static var trackCaloriesSub: String { tr("act_track_calories_sub") }
        static var trackSleep: String { tr("act_track_sleep") }
        static var trackSleepSub: String { tr("act_track_sleep_sub") }
        static var trackWater: String { tr("act_track_water") }
        static var trackWaterSub: String { tr("act_track_water_sub") }
        static var setGoalsTitle: String { tr("act_set_goals_title") }
        static var setGoalsSub: String { tr("act_set_goals_sub") }
        static var activeGoalsTitle: String { tr("act_active_goals_title") }
        static var openGoals: String { tr("act_open_goals") }
        static var stepsOf: String { tr("act_steps_of") }
        static var outOf: String { tr("act_out_of") }
        static var outOfHours: String { tr("act_out_of_hours") }
        static var outOfLiters: String { tr("act_out_of_liters") }
        static var sleepValue: String { tr("act_sleep_value") }
        static var waterValue: String { tr("act_water_value") }
        static var weightValue: String { tr("act_weight_value") }
        static var weightGoal: String { tr("act_weight_goal") }
        static var chartTitle: String { tr("act_chart_title") }
        static var achievementsTitle: String { tr("act_achievements_title") }
        static var recentTitle: String { tr("act_recent_title") }
        static var recentEmpty: String { tr("act_recent_empty") }
        static var recentMeta: String { tr("act_recent_meta") }
        static var todayTime: String { tr("act_today_time") }
        static var todayDate: String { tr("act_today_date") }
        static var stepCategoryTitle: String { tr("act_step_cat_title") }
        static var stepCategorySub: String { tr("act_step_cat_sub") }
        static var stepTypeTitle: String { tr("act_step_type_title") }
        static var stepTypeSub: String { tr("act_step_type_sub") }
        static var stepDetailsTitle: String { tr("act_step_details_title") }
        static var stepDetailsSub: String { tr("act_step_details_sub") }
        static var stepReviewTitle: String { tr("act_step_review_title") }
        static var stepReviewSub: String { tr("act_step_review_sub") }
        static var searchPlaceholder: String { tr("act_search") }
        static var change: String { tr("act_change") }
        static var duration: String { tr("act_duration") }
        static var minUnit: String { tr("act_min") }
        static var dateTime: String { tr("act_datetime") }
        static var intensity: String { tr("act_intensity") }
        static var notes: String { tr("act_notes") }
        static var notesPlaceholder: String { tr("act_notes_ph") }
        static var activityLabel: String { tr("act_activity_label") }
        static var successTitle: String { tr("act_success_title") }
        static var successSub: String { tr("act_success_sub") }
        static var viewInActivity: String { tr("act_view_in") }
        static var addAnother: String { tr("act_add_another") }

        static func weekdayShort(_ calendarWeekday: Int) -> String {
            // Calendar: 1=Sun … 7=Sat
            switch calendarWeekday {
            case 2: return tr("goals_day_mon")
            case 3: return tr("goals_day_tue")
            case 4: return tr("goals_day_wed")
            case 5: return tr("goals_day_thu")
            case 6: return tr("goals_day_fri")
            case 7: return tr("goals_day_sat")
            default: return tr("goals_day_sun")
            }
        }

        static func categoryTitle(_ c: ActivityCategory) -> String {
            switch c {
            case .workouts: return tr("act_cat_workouts")
            case .walkRun: return tr("act_cat_walk_run")
            case .adaptive: return tr("act_cat_adaptive")
            case .sport: return tr("act_cat_sport")
            case .everyday: return tr("act_cat_everyday")
            }
        }

        static func categorySub(_ c: ActivityCategory) -> String {
            switch c {
            case .workouts: return tr("act_cat_workouts_sub")
            case .walkRun: return tr("act_cat_walk_run_sub")
            case .adaptive: return tr("act_cat_adaptive_sub")
            case .sport: return tr("act_cat_sport_sub")
            case .everyday: return tr("act_cat_everyday_sub")
            }
        }

        static func typeTitle(_ t: ActivityTypeKey) -> String {
            switch t {
            case .strength: return tr("act_type_strength")
            case .cardio: return tr("act_type_cardio")
            case .run: return tr("act_type_run")
            case .bike: return tr("act_type_bike")
            case .swim: return tr("act_type_swim")
            case .yoga: return tr("act_type_yoga")
            case .other: return tr("act_type_other")
            }
        }

        static func filterTitle(_ key: String) -> String {
            switch key {
            case "strength": return tr("act_filter_strength")
            case "cardio": return tr("act_filter_cardio")
            case "sport": return tr("act_filter_sport")
            default: return tr("act_filter_all")
            }
        }

        static func intensityTitle(_ i: ActivityIntensity) -> String {
            switch i {
            case .light: return tr("act_intensity_light")
            case .medium: return tr("act_intensity_medium")
            case .high: return tr("act_intensity_high")
            }
        }

        static func achievementLabel(_ def: AchievementDef) -> String {
            switch def.id {
            case "steps_7000": return tr("act_ach_steps")
            case "kcal_300": return tr("act_ach_kcal")
            case "water_2l": return tr("act_ach_water")
            case "sleep_8h": return tr("act_ach_sleep")
            case "weight_goal": return tr("act_ach_weight")
            case "workout_1": return tr("act_ach_workout")
            default: return def.id
            }
        }
    }

    enum Watch {
        static var screenTitle: String { tr("watch_screen_title") }
        static var connect: String { tr("watch_connect") }
        static var disconnect: String { tr("watch_disconnect") }
        static var forget: String { tr("watch_forget") }
        static var forgetConfirm: String { tr("watch_forget_confirm") }
        static var forgetConfirmBody: String { tr("watch_forget_confirm_body") }
        static var forgetAction: String { tr("watch_forget_action") }
        static var cancel: String { tr("watch_cancel") }
        static var autoConnect: String { tr("watch_auto_connect") }
        static var autoConnectSub: String { tr("watch_auto_connect_sub") }
        static var lastSync: String { tr("watch_last_sync") }
        static var battery: String { tr("watch_battery") }
        static var todayTime: String { tr("watch_today_time") }
        static var neverSynced: String { tr("watch_never_synced") }
        static var bannerDisconnectedTitle: String { tr("watch_banner_off_title") }
        static var bannerDisconnectedSub: String { tr("watch_banner_off_sub") }
        static var bannerConnectedTitle: String { tr("watch_banner_on_title") }
        static var bannerConnectedSub: String { tr("watch_banner_on_sub") }
        static var functionsTitle: String { tr("watch_functions_title") }
        static var featActivity: String { tr("watch_feat_activity") }
        static var featActivitySub: String { tr("watch_feat_activity_sub") }
        static var featHeart: String { tr("watch_feat_heart") }
        static var featHeartSub: String { tr("watch_feat_heart_sub") }
        static var featSleep: String { tr("watch_feat_sleep") }
        static var featSleepSub: String { tr("watch_feat_sleep_sub") }
        static var featWater: String { tr("watch_feat_water") }
        static var featWaterSub: String { tr("watch_feat_water_sub") }
        static var settingsTitle: String { tr("watch_settings_title") }
        static var setFaces: String { tr("watch_set_faces") }
        static var facesTitle: String { tr("watch_faces_title") }
        static var facesSubtitle: String { tr("watch_faces_subtitle") }
        static var facesHint: String { tr("watch_faces_hint") }
        static var facesStyleFormat: String { tr("watch_faces_style_format") }
        static var facesStyle1Title: String { tr("watch_faces_style1_title") }
        static var facesStyle1Sub: String { tr("watch_faces_style1_sub") }
        static var facesStyle1Tag: String { tr("watch_faces_style1_tag") }
        static var facesStyle2Title: String { tr("watch_faces_style2_title") }
        static var facesStyle2Sub: String { tr("watch_faces_style2_sub") }
        static var facesStyle2Tag: String { tr("watch_faces_style2_tag") }
        static var facesStyle3Title: String { tr("watch_faces_style3_title") }
        static var facesStyle3Sub: String { tr("watch_faces_style3_sub") }
        static var facesStyle3Tag: String { tr("watch_faces_style3_tag") }
        static var facesStyleGenericSub: String { tr("watch_faces_style_generic_sub") }
        static var facesStyleGenericTag: String { tr("watch_faces_style_generic_tag") }
        static var facesActive: String { tr("watch_faces_active") }
        static var facesApply: String { tr("watch_faces_apply") }
        static var facesApplied: String { tr("watch_faces_applied") }
        static var facesApplyFailed: String { tr("watch_faces_apply_failed") }
        static var facesNeedWatchTitle: String { tr("watch_faces_need_watch_title") }
        static var facesNeedWatchBody: String { tr("watch_faces_need_watch_body") }
        static var facesUnsupportedTitle: String { tr("watch_faces_unsupported_title") }
        static var facesUnsupportedBody: String { tr("watch_faces_unsupported_body") }
        static var setNotifications: String { tr("watch_set_notifications") }
        static var setNotificationsSub: String { tr("watch_set_notifications_sub") }
        static var setSync: String { tr("watch_set_sync") }
        static var setSyncSub: String { tr("watch_set_sync_sub") }
        static var setMore: String { tr("watch_set_more") }
        static var setMoreSub: String { tr("watch_set_more_sub") }
        static var deferredSleepBody: String { tr("watch_deferred_sleep") }
        static var deferredWaterBody: String { tr("watch_deferred_water") }
        static var deferredFacesBody: String { tr("watch_deferred_faces") }
        static var deferredMoreBody: String { tr("watch_deferred_more") }

        static var flowTitle: String { tr("watch_flow_title") }
        static var flowSearchTitle: String { tr("watch_flow_search_title") }
        static var flowConnectingTitle: String { tr("watch_flow_connecting_title") }
        static var flowPermissionsTitle: String { tr("watch_flow_permissions_title") }
        static var flowSuccessTitle: String { tr("watch_flow_success_title") }
        static var prepHeadline: String { tr("watch_prep_headline") }
        static var prepSub: String { tr("watch_prep_sub") }
        static var prepPower: String { tr("watch_prep_power") }
        static var prepBluetooth: String { tr("watch_prep_bluetooth") }
        static var prepNearby: String { tr("watch_prep_nearby") }
        static var searchHeadline: String { tr("watch_search_headline") }
        static var searchSub: String { tr("watch_search_sub") }
        static var foundDevices: String { tr("watch_found_devices") }
        static var searching: String { tr("watch_searching") }
        static var dontSeeWatch: String { tr("watch_dont_see") }
        static var connectingHeadline: String { tr("watch_connecting_headline") }
        static var connectingSub: String { tr("watch_connecting_sub") }
        static var phaseFound: String { tr("watch_phase_found") }
        static var phaseLink: String { tr("watch_phase_link") }
        static var phasePermissions: String { tr("watch_phase_permissions") }
        static var phaseSync: String { tr("watch_phase_sync") }
        static var phaseFinish: String { tr("watch_phase_finish") }
        static var connectFailed: String { tr("watch_connect_failed") }
        static var retry: String { tr("watch_retry") }
        static var permissionsHeadline: String { tr("watch_perm_headline") }
        static var permissionsSub: String { tr("watch_perm_sub") }
        static var permBluetooth: String { tr("watch_perm_bt") }
        static var permBluetoothSub: String { tr("watch_perm_bt_sub") }
        static var permNotifications: String { tr("watch_perm_notif") }
        static var permNotificationsSub: String { tr("watch_perm_notif_sub") }
        static var permHealth: String { tr("watch_perm_health") }
        static var permHealthSub: String { tr("watch_perm_health_sub") }
        static var permLocation: String { tr("watch_perm_location") }
        static var permLocationSub: String { tr("watch_perm_location_sub") }
        static var successSub: String { tr("watch_success_sub") }
        static var goToMyWatch: String { tr("watch_go_my") }
        static var setupLater: String { tr("watch_setup_later") }
    }

    enum About {
        static var title: String { tr("about_title") }
        static var versionFormat: String { tr("about_version_format") }
        static var tagline: String { tr("about_tagline") }
        static var missionTitle: String { tr("about_mission_title") }
        static var missionBody: String { tr("about_mission_body") }
        static var featureTrackTitle: String { tr("about_feat_track_title") }
        static var featureTrackBody: String { tr("about_feat_track_body") }
        static var featureAchieveTitle: String { tr("about_feat_achieve_title") }
        static var featureAchieveBody: String { tr("about_feat_achieve_body") }
        static var featureHabitsTitle: String { tr("about_feat_habits_title") }
        static var featureHabitsBody: String { tr("about_feat_habits_body") }
        static var featureMotivateTitle: String { tr("about_feat_motivate_title") }
        static var featureMotivateBody: String { tr("about_feat_motivate_body") }
        static var disclaimerTitle: String { tr("about_disclaimer_title") }
        static var disclaimerBody: String { tr("about_disclaimer_body") }
        static var disclaimerWarn: String { tr("about_disclaimer_warn") }
        static var contactTitle: String { tr("about_contact_title") }
        static var contactSub: String { tr("about_contact_sub") }
        /// Canonical support inbox (same in all languages).
        static var contactEmail: String { "tamyrflow@gmail.com" }
    }

    enum Pulse {
        static var title: String { tr("pulse_title") }
        static var close: String { tr("pulse_close") }
        static var gotIt: String { tr("pulse_got_it") }
        static var retry: String { tr("pulse_retry") }
        static var support: String { tr("pulse_support") }
        static var connectWatch: String { tr("pulse_connect_watch") }
        static var howItWorks: String { tr("pulse_how_it_works") }
        static var refreshData: String { tr("pulse_refresh_data") }
        static var noData: String { tr("pulse_no_data") }
        static var bpmUnit: String { tr("pulse_bpm_unit") }
        static var today: String { tr("pulse_today") }
        static var yesterday: String { tr("pulse_yesterday") }
        static var lastMeasurement: String { tr("pulse_last_measurement") }
        static var sourceLabel: String { tr("pulse_source_label") }
        static var sourceWatch: String { tr("pulse_source_watch") }
        static var sourceAppleHealth: String { tr("pulse_source_apple_health") }
        static var sourceManual: String { tr("pulse_source_manual") }
        static var watchConnected: String { tr("pulse_watch_connected") }
        static var watchDisconnected: String { tr("pulse_watch_disconnected") }
        static var newDataAvailable: String { tr("pulse_new_data_available") }
        static var updateHint: String { tr("pulse_update_hint") }
        static var syncHint: String { tr("pulse_sync_hint") }
        static var measureNow: String { tr("pulse_measure_now") }
        static var measuringTitle: String { tr("pulse_measuring_title") }
        static var measuringBody: String { tr("pulse_measuring_body") }
        static var averageTitle: String { tr("pulse_average_title") }
        static var vsPrevDay: String { tr("pulse_vs_prev_day") }
        static var vsPrevWeek: String { tr("pulse_vs_prev_week") }
        static var vsPrevMonth: String { tr("pulse_vs_prev_month") }
        static var dynamicsTitle: String { tr("pulse_dynamics_title") }
        static var chartEmptySub: String { tr("pulse_chart_empty_sub") }
        static var chartEmptySubConnected: String { tr("pulse_chart_empty_sub_connected") }
        static var minimum: String { tr("pulse_minimum") }
        static var maximum: String { tr("pulse_maximum") }
        static var zonesTitle: String { tr("pulse_zones_title") }
        static var zonesInsufficient: String { tr("pulse_zones_insufficient") }
        static var zoneRest: String { tr("pulse_zone_rest") }
        static var zoneLight: String { tr("pulse_zone_light") }
        static var zoneMid: String { tr("pulse_zone_mid") }
        static var zoneHigh: String { tr("pulse_zone_high") }
        static var recentTitle: String { tr("pulse_recent_title") }
        static var seeAll: String { tr("pulse_see_all") }
        static var disclaimer: String { tr("pulse_disclaimer") }
        static var connectCTATitle: String { tr("pulse_connect_cta_title") }
        static var connectCTABody: String { tr("pulse_connect_cta_body") }
        static var syncingTitle: String { tr("pulse_syncing_title") }
        static var syncingBody: String { tr("pulse_syncing_body") }
        static var toastMeasureSuccess: String { tr("pulse_toast_measure_success") }
        static var toastSuccess: String { tr("pulse_toast_success") }
        static var historyTitle: String { tr("pulse_history_title") }
        static var historyEmptySub: String { tr("pulse_history_empty_sub") }
        static var periodDay: String { tr("pulse_period_day") }
        static var periodWeek: String { tr("pulse_period_week") }
        static var periodMonth: String { tr("pulse_period_month") }

        static var sheetAboutTitle: String { tr("pulse_sheet_about_title") }
        static var sheetAboutBody: String { tr("pulse_sheet_about_body") }
        static var sheetHowTitle: String { tr("pulse_sheet_how_title") }
        static var sheetHowBody: String { tr("pulse_sheet_how_body") }
        static var sheetProblemsTitle: String { tr("pulse_sheet_problems_title") }
        static var sheetProblemsBody: String { tr("pulse_sheet_problems_body") }
        static var sheetZonesTitle: String { tr("pulse_sheet_zones_title") }
        static var sheetZonesBody: String { tr("pulse_sheet_zones_body") }
        static var sheetDetailTitle: String { tr("pulse_sheet_detail_title") }
        static var sheetNoNewTitle: String { tr("pulse_sheet_nonew_title") }
        static var sheetNoNewBody: String { tr("pulse_sheet_nonew_body") }
        static var sheetErrorTitle: String { tr("pulse_sheet_error_title") }
        static var sheetErrorBody: String { tr("pulse_sheet_error_body") }

        static var detailPulse: String { tr("pulse_detail_pulse") }
        static var detailWhen: String { tr("pulse_detail_when") }
        static var detailSource: String { tr("pulse_detail_source") }
        static var detailType: String { tr("pulse_detail_type") }
        static var detailDevice: String { tr("pulse_detail_device") }

        static func periodLabel(_ period: PulsePeriod) -> String {
            switch period {
            case .day: return periodDay
            case .week: return periodWeek
            case .month: return periodMonth
            }
        }
    }

    enum Indicators {
        static var screenTitle: String { tr("ind_screen_title") }
        static var subtitle: String { tr("ind_subtitle") }
        static var pickDate: String { tr("ind_pick_date") }
        static var periodAverages: String { tr("ind_period_averages") }
        static var averagePeriod: String { tr("ind_average_period") }
        static var coverageFormat: String { tr("ind_coverage_format") }
        static var noPeriodData: String { tr("ind_no_period_data") }
        static var previousPeriod: String { tr("ind_previous_period") }
        static var change: String { tr("ind_change") }
        static var noChange: String { tr("ind_no_change") }
        static var notEnoughCompare: String { tr("ind_not_enough_compare") }
        static var expand: String { tr("ind_expand") }
        static var collapse: String { tr("ind_collapse") }
        static var morePulse: String { tr("ind_more_pulse") }
        static var moreOxygen: String { tr("ind_more_oxygen") }
        static var moreTemperature: String { tr("ind_more_temperature") }
        static var morePressure: String { tr("ind_more_pressure") }
        static var moreHRV: String { tr("ind_more_hrv") }
        static var moreSteps: String { tr("ind_more_steps") }
        static var moreSleep: String { tr("ind_more_sleep") }
        static var trendAvg: String { tr("ind_trend_avg") }
        static var sleepValueFormat: String { tr("ind_sleep_value_format") }
        static var period7: String { tr("ind_period_7") }
        static var period30: String { tr("ind_period_30") }
        static var period90: String { tr("ind_period_90") }

        static func periodLabel(_ period: IndicatorsPeriod) -> String {
            switch period {
            case .days7: return period7
            case .days30: return period30
            case .days90: return period90
            }
        }

        static func title(for kind: IndicatorKind) -> String {
            switch kind {
            case .heartRate: return tr("ind_pulse")
            case .spo2: return tr("ind_spo2")
            case .temperature: return tr("ind_temp")
            case .bloodPressure: return tr("ind_pressure")
            case .steps: return tr("ind_steps")
            case .sleep: return tr("ind_sleep")
            }
        }

        static func unit(for kind: IndicatorKind) -> String {
            switch kind {
            case .heartRate: return tr("ind_unit_bpm")
            case .spo2: return tr("ind_unit_spo2")
            case .temperature: return tr("ind_unit_temp")
            case .bloodPressure: return tr("ind_unit_pressure")
            case .steps: return tr("ind_unit_steps")
            case .sleep: return tr("ind_unit_sleep")
            }
        }
    }

    enum Vital {
        static var averageTitle: String { tr("vital_average_title") }
        static var dynamicsTitle: String { tr("vital_dynamics_title") }
        static var toastMeasureSuccess: String { tr("vital_toast_measure_success") }
        static var historyTitle: String { tr("vital_history_title") }
        static var disclaimer: String { tr("vital_disclaimer") }
        static var connectCTATitle: String { tr("vital_connect_cta_title") }
        static var connectCTABody: String { tr("vital_connect_cta_body") }
        static var sheetAboutBody: String { tr("vital_sheet_about_body") }
        static var measuringBody: String { tr("vital_measuring_body") }

        static func measureNow(for kind: IndicatorKind) -> String {
            switch kind {
            case .spo2: return tr("vital_measure_spo2")
            case .temperature: return tr("vital_measure_temp")
            case .bloodPressure: return tr("vital_measure_pressure")
            case .steps: return tr("vital_measure_steps")
            case .sleep: return tr("vital_measure_sleep")
            default: return L10n.Pulse.measureNow
            }
        }

        static func measuringTitle(for kind: IndicatorKind) -> String {
            switch kind {
            case .spo2: return tr("vital_measuring_spo2_title")
            case .temperature: return tr("vital_measuring_temp_title")
            case .bloodPressure: return tr("vital_measuring_pressure_title")
            case .steps: return tr("vital_measuring_steps_title")
            case .sleep: return tr("vital_measuring_sleep_title")
            default: return L10n.Pulse.measuringTitle
            }
        }
    }

    enum Goals {
        static var screenTitle: String { tr("goals_screen_title") }
        static var emptyHeadline: String { tr("goals_empty_headline") }
        static var emptySub: String { tr("goals_empty_sub") }
        static var createCTA: String { tr("goals_create_cta") }
        static var createTitle: String { tr("goals_create_title") }
        static var editTitle: String { tr("goals_edit_title") }
        static var save: String { tr("goals_save") }
        static var done: String { tr("goals_done") }
        static var ok: String { tr("goals_ok") }
        static var edit: String { tr("goals_edit") }
        static var delete: String { tr("goals_delete") }
        static var errorTitle: String { tr("goals_error_title") }
        static var categoryTaken: String { tr("goals_category_taken") }
        static var historyTitle: String { tr("goals_history_title") }
        static var historyStub: String { tr("goals_history_stub") }
        static var historyEmpty: String { tr("goals_history_empty") }
        static var historyClose: String { tr("goals_history_close") }
        static var historyTargetFormat: String { tr("goals_history_target_format") }
        static var summaryFormat: String { tr("goals_summary_format") }
        static var stepCategoryTitle: String { tr("goals_step_category_title") }
        static var stepCategorySub: String { tr("goals_step_category_sub") }
        static var stepTargetTitle: String { tr("goals_step_target_title") }
        static var stepPeriodTitle: String { tr("goals_step_period_title") }
        static var stepPeriodSub: String { tr("goals_step_period_sub") }
        static var stepRemindersTitle: String { tr("goals_step_reminders_title") }
        static var stepRemindersSub: String { tr("goals_step_reminders_sub") }
        static var remindersToggle: String { tr("goals_reminders_toggle") }
        static var reminderTime: String { tr("goals_reminder_time") }
        static var successTitle: String { tr("goals_success_title") }
        static var successSub: String { tr("goals_success_sub") }
        static var notificationsDenied: String { tr("goals_notifications_denied") }

        static var notifyWaterTitle: String { tr("goals_notify_water_title") }
        static var notifyWaterBody: String { tr("goals_notify_water_body") }
        static var notifyActivityTitle: String { tr("goals_notify_activity_title") }
        static var notifyActivityBody: String { tr("goals_notify_activity_body") }
        static var notifySleepTitle: String { tr("goals_notify_sleep_title") }
        static var notifySleepBody: String { tr("goals_notify_sleep_body") }
        static var notifyStepsTitle: String { tr("goals_notify_steps_title") }
        static var notifyStepsBody: String { tr("goals_notify_steps_body") }
        static var notifyWeightTitle: String { tr("goals_notify_weight_title") }
        static var notifyWeightBody: String { tr("goals_notify_weight_body") }
        static var notifyProgressTitle: String { tr("goals_notify_progress_title") }
        static var notifyProgressBody: String { tr("goals_notify_progress_body") }

        static func title(for category: GoalCategory) -> String {
            switch category {
            case .steps: return tr("goals_cat_steps")
            case .activity: return tr("goals_cat_activity")
            case .sleep: return tr("goals_cat_sleep")
            case .water: return tr("goals_cat_water")
            case .weight: return tr("goals_cat_weight")
            }
        }

        static func stepTargetSub(for category: GoalCategory) -> String {
            switch category {
            case .steps: return tr("goals_step_target_sub_steps")
            case .activity: return tr("goals_step_target_sub_activity")
            case .sleep: return tr("goals_step_target_sub_sleep")
            case .water: return tr("goals_step_target_sub_water")
            case .weight: return tr("goals_step_target_sub_weight")
            }
        }

        static func unitHint(for category: GoalCategory) -> String {
            switch category {
            case .steps: return tr("goals_unit_steps")
            case .activity: return tr("goals_unit_kcal")
            case .sleep: return tr("goals_unit_hours")
            case .water: return tr("goals_unit_liters")
            case .weight: return tr("goals_unit_kg")
            }
        }

        static func periodTitle(_ period: GoalPeriod) -> String {
            switch period {
            case .daily: return tr("goals_period_daily")
            case .weekly: return tr("goals_period_weekly")
            case .monthly: return tr("goals_period_monthly")
            }
        }

        static func weekdayShort(_ isoDay: Int) -> String {
            switch isoDay {
            case 1: return tr("goals_day_mon")
            case 2: return tr("goals_day_tue")
            case 3: return tr("goals_day_wed")
            case 4: return tr("goals_day_thu")
            case 5: return tr("goals_day_fri")
            case 6: return tr("goals_day_sat")
            default: return tr("goals_day_sun")
            }
        }

        static func progressLabel(current: Double, target: Double, category: GoalCategory) -> String {
            let cur = formatValue(current, category: category)
            let tgt = formatValue(target, category: category)
            let unit = unitHint(for: category)
            return String(format: tr("goals_progress_format"), cur, tgt, unit)
        }

        private static func formatValue(_ value: Double, category: GoalCategory) -> String {
            switch category {
            case .steps, .activity, .weight:
                return "\(Int(value.rounded()))"
            case .sleep, .water:
                let n = (value * 10).rounded() / 10
                return n == floor(n) ? "\(Int(n))" : String(format: "%.1f", n)
            }
        }
    }
}

/// Non-observable access to the active language bundle (set by `LanguageStore`).
enum LanguageStoreBootstrap {
    nonisolated(unsafe) static var bundle: Bundle = .main
    /// Active in-app language (`kk` / `ru` / `en`). Do not use `bundle.preferredLocalizations`.
    nonisolated(unsafe) static var code: String = "ru"
}
