extends RefCounted

const Cup := preload("res://scripts/game/tournament.gd")
const Venue := preload("res://scripts/game/venue.gd")
var prefix := "user://spin_career_"
var wins := 0
var games := 0
var xp := 0
var coins := 0
var last_slot := -1
var warning := ""
var blocked := false

func level() -> int:
    return 1 + floori(xp / 100.0)

func rival() -> int:
    return wins % 7 + 1

func difficulty() -> int:
    return mini(2, floori(wins / 3.0))

func summary() -> String:
    return "Lv.%d   XP %d/100   金幣 %d   %d 勝 %d 敗" % [level(), xp % 100, coins, wins, games - wins]

func route() -> String:
    return "第 %d 季  %d/7   對手 %s   %s場   %s" % [1 + floori(wins / 7.0), rival(),
        Cup.NAMES[rival()], Venue.NAMES[wins % 3], ["入門", "標準", "挑戰"][difficulty()]]

func path(slot: int) -> String:
    return prefix + str(slot) + ".json"

func read_slot(slot: int) -> Dictionary:
    var file := FileAccess.open(path(slot), FileAccess.READ)
    if not file or file.get_length() > 1024:
        return {}
    var parser := JSON.new()
    if parser.parse(file.get_as_text()) != OK:
        return {}
    var data = parser.data
    if not data is Dictionary or data.get("version") not in [1.0, 2.0]:
        return {}
    if data.version == 1:
        data.owned = 0.0
        data.revision = data.get("games")
    for key in ["games", "wins", "xp", "coins", "revision", "owned"]:
        var n = data.get(key)
        if not n is float or n < 0 or n > 1000000000 or floor(n) != n:
            return {}
    if data.wins > data.games or data.owned >= 4194304 or data.revision < data.games:
        return {}
    return data

func restore() -> void:
    var invalid := false
    for slot in 2:
        if not FileAccess.file_exists(path(slot)):
            continue
        var data := read_slot(slot)
        if data.is_empty():
            invalid = true
        elif last_slot < 0 or data.revision > revision:
            revision = int(data.revision)
            owned = int(data.owned)
            games = int(data.games)
            wins = int(data.wins)
            xp = int(data.xp)
            coins = int(data.coins)
            last_slot = slot
    blocked = invalid and last_slot < 0
    if invalid:
        warning = "無有效存檔，暫停寫入" if blocked else "已從備份恢復"

func save() -> bool:
    if blocked:
        return false
    var slot := 1 if last_slot == 0 else 0
    var file := FileAccess.open(path(slot), FileAccess.WRITE)
    if not file:
        return false
    file.store_string(JSON.stringify({"version":2, "revision":maxi(revision+1, games), "owned":owned, "games":games, "wins":wins, "xp":xp, "coins":coins}))
    file.close()
    var data := read_slot(slot)
    if data.is_empty() or data.games != games or data.wins != wins or data.xp != xp or data.coins != coins or data.owned != owned or data.revision != maxi(revision+1, games):
        return false
    last_slot = slot
    revision = int(data.revision)
    return true

func reward(won: bool) -> String:
    var old := level()
    var finale := won and rival() == 7
    var gain := 10
    var gold := 5
    if won:
        gain = 40 + 10 * difficulty() + (50 if finale else 0)
        gold = 20 + 5 * difficulty() + (50 if finale else 0)
        wins += 1
    games += 1
    xp += gain
    coins += gold
    warning = "" if save() else "存檔失敗，僅本次有效"
    return "%s  +%d XP  +%d 金幣  Lv.%d%s  %s" % [
        "賽季冠軍" if finale else ("晉級" if won else "再接再厲"), gain, gold, level(),
        " 升級！" if level() > old else "", "已存檔" if warning.is_empty() else warning]

const Parts := preload("res://scripts/game/workshop.gd")
const TIERS := ["基本", "精良", "稀有", "史詩"]
const COST := [0, 20, 40, 70]
const RANK := [[0, 1, 0, 2, 0, 2, 0, 3], [0, 1, 0, 0, 0, 3], [1, 0, 1, 2, 0, 0, 3, 0]]
var owned := 0
var revision := 0

func bit(slot: int, item: int) -> int:
    return 1 << ([0, 8, 14][slot] + item)

func unlocked(slot: int, item: int) -> bool:
    return RANK[slot][item] == 0 or (owned & bit(slot, item)) != 0

func allowed(parts: Vector3i) -> bool:
    for slot in 3:
        if not unlocked(slot, parts[slot]):
            return false
    return true

func purchase(slot: int, item: int) -> String:
    if slot < 0 or slot >= 3 or item < 0 or item >= RANK[slot].size():
        return "無效零件"
    if unlocked(slot, item):
        return "已收藏"
    var price: int = COST[RANK[slot][item]]
    if coins < price:
        return "金幣不足"
    coins -= price
    owned |= bit(slot, item)
    if not save():
        coins += price
        owned &= ~bit(slot, item)
        return "無法存檔，未扣款"
    warning = ""
    return "已解鎖 %s，可在生涯工坊套用" % Parts.CATALOG[slot][item]
