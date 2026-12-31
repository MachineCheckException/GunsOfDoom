extends RefCounted
## Pure formatting and validation shared by the entry form and the broker client.
const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const ERRORS := {
	"invalid_code": "Нужно 6 символов. Латиница без I и O, цифры от 2 до 9",
	"closed": "Комната закрыта или код устарел. Уточните код у ведущего",
	"full": "Все места заняты. Попросите ведущего увеличить состав",
	"busy": "Матч уже идёт. Дождитесь возвращения в лобби",
	"starting": "Ведущий ещё подключается. Попробуйте через пару секунд",
	"limit": "Сервер занят. Попробуйте чуть позже",
	"unavailable": "Сервер недоступен. Проверьте соединение и повторите попытку",
	"invalid_request": "Не удалось открыть комнату. Проверьте версию игры",
}

static func message(reason: String) -> String:
	return ERRORS.get(reason, "Не удалось подключиться к комнате")

static func code(value: String) -> String:
	var raw := value.strip_edges().replace(" ", "").replace("-", "")
	if raw.length() != 6:
		return ""
	for index in raw.length():
		if raw.unicode_at(index) > 127 or raw[index].to_upper() not in ALPHABET:
			return ""
	return raw.to_upper()

# Only accept the broker's base URL. A local development instance may use
# plain HTTP. Paths, credentials, query strings and fragments are not saved.
static func endpoint(value: String) -> String:
	var url := value.strip_edges().to_lower().trim_suffix("/")
	var parts := url.split("://")
	if parts.size() != 2 or parts[0] not in ["https", "http"]:
		return ""
	var authority := parts[1]
	var host := authority
	var colon := authority.rfind(":")
	if colon >= 0 and colon > authority.rfind("]"):
		var port := authority.substr(colon + 1)
		if port.is_empty() or port.length() > 5 or not port.is_valid_int() or port[0] not in "0123456789":
			return ""
		if port.to_int() < 1 or port.to_int() > 65535:
			return ""
		host = authority.left(colon)
	if parts[0] == "http" and host not in ["localhost", "127.0.0.1", "[::1]"]:
		return ""
	if host.begins_with("[") and host.ends_with("]"):
		var ip := host.substr(1, host.length() - 2)
		return url if ":" in ip and ip.is_valid_ip_address() else ""
	if host.is_empty() or host.length() > 253:
		return ""
	for label in host.split("."):
		if label.is_empty() or label.length() > 63 or label.begins_with("-") or label.ends_with("-"):
			return ""
		for ch in label:
			if ch not in "abcdefghijklmnopqrstuvwxyz0123456789-":
				return ""
	if host.get_slice(".", host.count(".")).is_valid_int() and not host.is_valid_ip_address():
		return ""
	return url
