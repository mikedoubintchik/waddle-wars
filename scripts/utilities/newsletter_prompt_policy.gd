class_name NewsletterPromptPolicy
extends RefCounted
## Device-local one-time nudge gating for the optional Penguin Club newsletter.

const MIN_COMPLETED_RUNS := 2
const SETTING_SECTION := "online"
const SETTING_KEY := "newsletter_status"


static func status() -> String:
	var raw: Variant = SettingsManager.get_setting(SETTING_SECTION, SETTING_KEY)
	return String(raw) if raw is String else ""


static func should_offer(runs_finished: int, current_status: String,
		review_requested: bool, is_daily: bool, is_new_best: bool = false) -> bool:
	if GameConfig.is_portal_build():
		return false
	if not current_status.is_empty() or review_requested or is_daily:
		return false
	return runs_finished >= MIN_COMPLETED_RUNS or (runs_finished >= 1 and is_new_best)


static func dismiss() -> void:
	if status().is_empty():
		SettingsManager.set_setting(SETTING_SECTION, SETTING_KEY, "dismissed")


static func mark_joined() -> void:
	SettingsManager.set_setting(SETTING_SECTION, SETTING_KEY, "subscribed_pending")
