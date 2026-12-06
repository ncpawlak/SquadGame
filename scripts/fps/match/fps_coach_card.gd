class_name FpsCoachCard
extends PanelContainer
## The coach's line at a pull or a return, as a card. The text comes from `message(context)`, a placeholder behind one function:
## when the post-game session's CoachVoice.sub_message(context) lands, return that from `message` (and, if it ships a card
## component, build it in `make`). Nothing else in the match reads the text.
##
## context: {kind: &"pulled" | &"bench_start" | &"returns", name: String (his tag), game: int (the next game, 1-based),
##           stamina: float (0..1, his stamina now), coach: String (the club's coach, if known)}

const PULLED := &"pulled"
const BENCH_START := &"bench_start"
const RETURNS := &"returns"


## PLACEHOLDER line. Swap for CoachVoice.sub_message(context) when it exists.
static func message(context: Dictionary) -> String:
	var stamina := int(round(float(context.get("stamina", 1.0)) * 100.0))
	match StringName(context.get("kind", PULLED)):
		BENCH_START:
			return "You are on the bench for game %d. Stay ready; I will bring you on when I need you." % int(context.get("game", 1))
		RETURNS:
			return "You are back in for game %d. You are at %d%% stamina, so pace yourself." % [int(context.get("game", 1)), stamina]
	return "I am taking you off for game %d. Get your breath back (%d%% stamina); you may be back on soon." % [int(context.get("game", 1)), stamina]


static func title_of(context: Dictionary) -> String:
	match StringName(context.get("kind", PULLED)):
		BENCH_START:
			return "ON THE BENCH"
		RETURNS:
			return "BACK IN"
	return "SUBBED OUT"


static func make(context: Dictionary, accent := Color(0.95, 0.75, 0.2)) -> FpsCoachCard:
	var c := FpsCoachCard.new()
	c.name = "CoachCard"
	c.custom_minimum_size = Vector2(520, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	c.add_child(v)
	var head := Label.new()
	head.name = "Title"
	head.text = "COACH  -  %s" % title_of(context)
	head.add_theme_font_size_override("font_size", 22)
	head.add_theme_color_override("font_color", accent)
	v.add_child(head)
	var body := Label.new()
	body.name = "Line"
	body.text = message(context)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(480, 0)
	v.add_child(body)
	return c
