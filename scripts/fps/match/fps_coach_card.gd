class_name FpsCoachCard
extends PanelContainer
## The coach's line at a pull or a return, as a card. The text comes from `message(context)`, which maps the
## context onto CoachVoice.sub_message. Nothing else in the match reads the text.
##
## context: {kind: &"pulled" | &"bench_start" | &"returns", name: String (his tag), game: int (the next game, 1-based),
##           stamina: float (0..1, only picks the wording), seed: int (optional), coach: String (the club's coach, if known)}

const PULLED := &"pulled"
const BENCH_START := &"bench_start"
const RETURNS := &"returns"


## The coach's words (CoachVoice.sub_message), never a number: only the fatigue band picks the wording. A start on the bench reads as
## a pull with no fatigue. The seed makes a replayed match say the same thing.
static func message(context: Dictionary) -> String:
	var kind := CoachVoice.BACK if StringName(context.get("kind", PULLED)) == RETURNS else CoachVoice.PULLED
	var tired := (1.0 - float(context.get("stamina", 1.0))) * 100.0 if StringName(context.get("kind", PULLED)) != BENCH_START else 0.0
	var seed_value := int(context.get("seed", int(context.get("game", 1)) * 31 + int(context.get("kind", PULLED) == RETURNS)))
	return CoachVoice.sub_message({"kind": kind, "seed": seed_value, "fatigue": clampf(tired, 0.0, 100.0)})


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
