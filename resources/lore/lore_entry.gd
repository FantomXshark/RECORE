class_name LoreEntry
extends Resource
## RE:CORE / Part 8: one readable entry of the Archive (Архив).
##
## Entries live in resources/lore/entries/*.tres and are listed by the catalog
## resources/lore/archive_entries.gd (ArchiveEntries). The player unlocks them
## by progress; SaveManager stores the unlocked ids in "unlocked_lore" inside
## savegame.json and the Archive UI shows only the unlocked entries.

## Stable identifier written to the save (e.g. "entry_01_the_rift").
@export var id: String = ""
## Heading shown in the entry list and in the reader ("Запись 01: Раскол").
@export var title: String = ""
## Short category line above the title ("Хроника Раскола").
@export var category: String = ""
## Display order in the Archive list (ascending).
@export var order: int = 0
## One-line teaser shown next to the title.
@export var summary: String = ""
## Full entry text, paragraphs separated by blank lines.
@export_multiline var body: String = ""
## Progress condition that unlocks the entry: one of the
## ArchiveEntries.CONDITION_* constants ("start", "enter_dungeon",
## "defeat_boss").
@export var unlock_condition: String = "start"
## Player-facing explanation of how the entry is unlocked.
@export var unlock_hint: String = ""
## Accent colour of the entry (the Archive uses it for the category line).
@export var accent_color: Color = Color("5fe0d4")


## The unlock condition as human-readable Russian text.
func get_condition_title() -> String:
	match unlock_condition:
		"start":
			return "Доступна с самого начала"
		"enter_dungeon":
			return "Открывается при первом входе в подземелье"
		"defeat_boss":
			return "Открывается после победы над Хранителем Руин"
	return "Условие открытия неизвестно"
