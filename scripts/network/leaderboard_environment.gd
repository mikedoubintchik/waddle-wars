extends RefCounted
## Score routing only. Account/profile/save/auth retain their production API.
const PRODUCTION := "https://waddle-wars-leaderboard.ninjaconsultingllc.workers.dev"
const STAGING := "https://waddle-wars-leaderboard-staging.ninjaconsultingllc.workers.dev"

static func select(configured: String, editor: bool, debug_build: bool, hostname: String) -> String:
	var host := hostname.to_lower()
	if editor or debug_build or host in ["localhost", "127.0.0.1", "::1", "[::1]"]:
		return "staging"
	return "production" if configured == "production" else "staging"

static func current() -> String:
	var hostname := ""
	if OS.has_feature("web") and not GameConfig.is_headless():
		var host: Variant = JavaScriptBridge.eval("window.location.hostname", true)
		if host is String: hostname = host
	return select(String(ProjectSettings.get_setting("leaderboard/environment", "staging")),
		OS.has_feature("editor"), OS.is_debug_build(), hostname)

static func endpoint(environment: String) -> String:
	return PRODUCTION if environment == "production" else STAGING
