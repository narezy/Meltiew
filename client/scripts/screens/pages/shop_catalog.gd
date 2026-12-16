extends RefCounted

const LABELS := {
	"all_items": ["All items", "Все товары"],
	"search": ["Search items", "Поиск товаров"],
	"ownership": ["Ownership", "Владение"],
	"any_ownership": ["Any status", "Все статусы"],
	"owned": ["Owned", "Уже есть"],
	"not_owned": ["Not owned", "Ещё нет"],
	"price": ["Price", "Цена"],
	"any_price": ["Any price", "Любая цена"],
	"free": ["Free", "Бесплатно"],
	"affordable": ["Can afford", "По средствам"],
	"sort": ["Sort by", "Сортировка"],
	"featured": ["Catalog order", "По каталогу"],
	"name": ["Name A–Z", "По названию"],
	"low_pieces": ["Pieces: low first", "Кусочки: по цене"],
	"low_orbs": ["Orbs: low first", "Опыт: по цене"],
	"results": ["Shown: {0}", "Показано: {0}"],
	"empty": ["No items match these filters.", "Нет товаров с такими фильтрами."],
	"reset_filters": ["Reset filters", "Сбросить фильтры"],
	"more_clothes": ["Load more clothing", "Показать ещё одежду"],
	"more_matches_clothes": ["Search covers item names in the clothing catalog.", "Поиск одежды работает по названию."],
	"details_empty": ["Select an item", "Выбери товар"],
	"details_hint": ["Open an item to see its price, try it on, or wear it.", "Открой товар, чтобы узнать цену, примерить или надеть его."],
	"details": ["Item details", "О товаре"],
	"try": ["Try on", "Примерить"],
	"undo_try": ["Undo try-on", "Отменить примерку"],
	"preview": ["Look preview", "Примерочная"],
	"open_avatar": ["Open in Avatar", "Открыть в «Аватаре»"],
	"back_to_shop": ["Back to catalog", "Назад к каталогу"],
	"community": ["Community: {0}", "Сообщество: {0}"],
	"creator": ["Creator: {0}", "Автор: {0}"],
	"builtin": ["Built-in catalog", "Стандартный каталог"],
	"face": ["Face", "Лицо"],
	"shirt": ["Shirt", "Майка"],
	"accessory": ["Accessory", "Аксессуар"],
	"hat": ["Headwear", "Головной убор"],
	"halo": ["Halo", "Нимб"],
	"ears": ["Ears", "Уши"],
	"hair": ["Hair accessory", "Аксессуар для волос"],
	"back": ["Back accessory", "Аксессуар на спину"],
	"neck": ["Neck accessory", "Аксессуар на шею"],
	"face_slot": ["Face accessory", "Аксессуар на лицо"],
	"pieces_amount": ["{0} pieces", "{0} кус."],
	"orbs_amount": ["{0} orbs", "{0} опыта"],
	"buy_price": ["Buy · {0}", "Купить · {0}"],
	"short_pieces": ["Need {0} more pieces", "Не хватает кусочков: {0}"],
	"short_orbs": ["Need {0} more orbs", "Не хватает опыта: {0}"],
	"finish_write": ["Finish or cancel the current Shop action first.", "Сначала заверши или отмени текущее действие в магазине."],
	"price_changed": ["The price changed. Review it before buying.", "Цена изменилась. Проверь её перед покупкой."],
	"try_only": ["Trying items on doesn't buy them.", "Примерка не покупает товары."],
	"shop_unavailable": ["Shop items could not be loaded.", "Не удалось загрузить товары."],
	"clothing_unavailable": ["Clothing could not be loaded.", "Не удалось загрузить одежду."],
}


static func text(key: String, args: Array = []) -> String:
	if not LABELS.has(key):
		return L.t(key, args)
	var value: String = LABELS[key][1 if L.lang == "ru" else 0]
	for i in args.size():
		value = value.replace("{%d}" % i, str(args[i]))
	return value


static func item(kind: String, raw: Dictionary, rank: int, wardrobe: Array) -> Dictionary:
	var id := str(raw.get("id", ""))
	var prices := {}
	var price: Variant = raw.get("price")
	if kind == "clothing":
		if (price is int or price is float) and int(price) > 0:
			prices["pieces"] = int(price)
	elif price is Dictionary:
		for currency in ["pieces", "orbs"]:
			if int(price.get(currency, 0)) > 0:
				prices[currency] = int(price[currency])
	var name := id
	var names: Array[String] = []
	var title: Variant = raw.get("name", name)
	if title is Dictionary:
		name = str(title.get(L.lang, title.get("en", id)))
		for value in title.values():
			names.append(str(value))
	elif title is String:
		name = title
	var slot := str(raw.get("slot", ""))
	var kind_label := text("face")
	if kind == "accessory":
		kind_label = text("face_slot" if slot == "face" else (slot if LABELS.has(slot) else "accessory"))
	elif kind == "clothing":
		kind_label = text("shirt") if str(raw.get("kind", "shirt")) == "shirt" else L.t("clothing")
	var author: Variant = raw.get("community")
	var community := author is Dictionary
	if not community:
		author = raw.get("creator")
	var byline := text("builtin") if kind != "clothing" else ""
	var author_name := ""
	if author is Dictionary:
		author_name = str(author.get("name", author.get("display_name", author.get("username", ""))))
		if author_name != "":
			byline = text("community" if community else "creator", [author_name])
	var own := bool(raw.get("owned", false)) or id in wardrobe or (kind != "clothing" and prices.is_empty())
	names.append_array([name, id, kind_label, author_name])
	return {
		"key": kind + ":" + id, "kind": kind, "id": id, "name": name, "rank": rank, "prices": prices,
		"type": kind_label, "byline": byline, "search": " ".join(names).to_lower(), "owned": own,
		"sales": int(raw.get("sales", 0)), "created": int(raw.get("created_at", 0)),
		"image": str(raw.get("image", "")), "description": str(raw.get("description", "")),
	}


static func balance(wallet: Dictionary, currency: String) -> int:
	if currency == "pieces" and wallet.get("infinite", false):
		return 2147483647
	return maxi(0, int(wallet.get(currency, 0)))


static func affordable(item_row: Dictionary, wallet: Dictionary) -> bool:
	if item_row.owned or item_row.prices.is_empty():
		return true
	for currency: String in item_row.prices:
		if balance(wallet, currency) >= item_row.prices[currency]:
			return true
	return false


static func matches(row: Dictionary, category: String, query: String, status: String, price: String, wallet: Dictionary) -> bool:
	if category != "all" and row.kind != category:
		return false
	if status == "owned" and not row.owned or status == "unowned" and row.owned:
		return false
	if price == "free" and not row.prices.is_empty():
		return false
	if price in ["pieces", "orbs"] and not row.prices.has(price):
		return false
	if price == "affordable" and not affordable(row, wallet):
		return false
	for word in query.to_lower().split(" ", false):
		if not row.search.contains(word):
			return false
	return true


static func before(a: Dictionary, b: Dictionary, mode: String) -> bool:
	if mode in ["pieces", "orbs"]:
		var x := 0 if a.prices.is_empty() else int(a.prices.get(mode, 2147483647))
		var y := 0 if b.prices.is_empty() else int(b.prices.get(mode, 2147483647))
		if x != y:
			return x < y
	if mode == "featured":
		if a.kind != b.kind:
			var kinds := ["accessory", "face", "clothing"]
			return kinds.find(a.kind) < kinds.find(b.kind)
		if a.kind == "clothing":
			if a.sales != b.sales:
				return a.sales > b.sales
			if a.created != b.created:
				return a.created > b.created
		elif a.rank != b.rank:
			return a.rank < b.rank
	var cmp := str(a.name).naturalnocasecmp_to(str(b.name))
	return cmp < 0 if cmp != 0 else str(a.key) < str(b.key)
