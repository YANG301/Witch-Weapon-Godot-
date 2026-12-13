extends Label

# 基础设置
@export_group("Typewriter Settings")
@export var chars_per_second: float = 20.72
@export var auto_start: bool = true
@export var max_lines_per_page: int = 2

# 音效设置
@export_group("Sound Settings")
@export var typing_sound: AudioStream = preload("res://assets/audio/sound/UI_talk_v1.wav")
@export_range(0.0, 1.0) var sound_volume: float = 1.0
@export var play_sound_on_space: bool = false
@export var silent_char_delay: float = 0.05  # 静音字符的短暂延迟

var pages: Array[String] = []
var page_index: int = 0
var full_text: String = ""
var current_char_index: int = 0
var time_accumulator: float = 0.0
var is_typing: bool = false
var skip_next_sound: bool = false

var audio_player: AudioStreamPlayer

signal typing_finished
signal character_typed(character)

func _ready():
	_setup_audio_player()
	
	if auto_start:
		start_typewriter(text)

func _setup_audio_player():
	audio_player = AudioStreamPlayer.new()
	add_child(audio_player)
	
	if typing_sound:
		audio_player.stream = typing_sound
		audio_player.volume_db = linear_to_db(sound_volume)
		audio_player.bus = "SFX"

func start_typewriter(new_text: String):
	var normalized_text := new_text.replace("\r\n", "\n").replace("\\n", "\n")
	pages = _paginate(normalized_text)
	page_index = 0
	_start_page()

func advance_page() -> bool:
	if page_index + 1 >= pages.size():
		return false
	page_index += 1
	_start_page()
	return true

func has_more_pages() -> bool:
	return page_index + 1 < pages.size()

func _get_paragraph_break_flags() -> int:
	var flags := TextServer.BREAK_MANDATORY
	match autowrap_mode:
		TextServer.AUTOWRAP_ARBITRARY:
			flags |= TextServer.BREAK_GRAPHEME_BOUND
		TextServer.AUTOWRAP_WORD:
			flags |= TextServer.BREAK_WORD_BOUND
		TextServer.AUTOWRAP_WORD_SMART:
			flags |= TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		_:
			pass
	return flags

func _build_paragraph(content: String, active_font: Font, active_font_size: int, wrap_width: float, break_flags: int) -> TextParagraph:
	var paragraph := TextParagraph.new()
	paragraph.width = wrap_width
	paragraph.direction = TextServer.DIRECTION_AUTO
	paragraph.break_flags = break_flags
	paragraph.add_string(content, active_font, active_font_size, language)
	return paragraph

func _paginate(content: String) -> Array[String]:
	if content.is_empty() or max_lines_per_page <= 0:
		return [content]

	var active_font: Font = null
	var active_font_size: int = 16
	if label_settings:
		active_font = label_settings.font
		active_font_size = label_settings.font_size
	if not active_font:
		active_font = get_theme_font("font")
		active_font_size = get_theme_font_size("font_size")

	var wrap_width: float = size.x
	if wrap_width <= 0.0:
		wrap_width = offset_right - offset_left
	if not active_font or wrap_width <= 0.0:
		return [content]

	var break_flags := _get_paragraph_break_flags()
	var first_paragraph := _build_paragraph(content, active_font, active_font_size, wrap_width, break_flags)
	if first_paragraph.get_line_count() <= max_lines_per_page:
		return [content]

	var result: Array[String] = []
	var remaining := content
	var is_first := true
	while not remaining.is_empty():
		var paragraph: TextParagraph = first_paragraph if is_first else _build_paragraph(remaining, active_font, active_font_size, wrap_width, break_flags)
		is_first = false

		var line_count := paragraph.get_line_count()
		if line_count == 0:
			break

		var first_range := paragraph.get_line_range(0)
		var first_line := remaining.substr(first_range.x, first_range.y - first_range.x)
		if first_line.strip_edges().is_empty():
			if first_range.y <= 0:
				break
			remaining = remaining.substr(first_range.y)
			continue

		if line_count <= max_lines_per_page:
			var tail := remaining
			while tail.begins_with("\n"):
				tail = tail.substr(1)
			while tail.ends_with("\n"):
				tail = tail.substr(0, tail.length() - 1)
			if not tail.is_empty():
				result.append(tail)
			break

		var split_pos := paragraph.get_line_range(max_lines_per_page - 1).y
		if split_pos <= 0:
			result.append(remaining)
			break

		var page_text := remaining.substr(0, split_pos)
		while page_text.begins_with("\n"):
			page_text = page_text.substr(1)
		while page_text.ends_with("\n"):
			page_text = page_text.substr(0, page_text.length() - 1)
		if page_text.ends_with(" "):
			page_text = page_text.trim_suffix(" ")
		if not page_text.is_empty():
			result.append(page_text)
		remaining = remaining.substr(split_pos)

	if result.is_empty():
		return [content]
	return result

func _start_page():
	full_text = pages[page_index] if page_index < pages.size() else ""
	text = full_text
	visible_characters = 0
	current_char_index = 0
	time_accumulator = 0.0
	is_typing = true
	skip_next_sound = false

func _process(delta):
	if not is_typing:
		return
	
	time_accumulator += delta
	var time_per_char = 1.0 / chars_per_second
	
	# 如果当前字符是标点符号，使用更短的延迟
	if current_char_index < full_text.length():
		var next_char = full_text[current_char_index]
		if _is_punctuation(next_char):
			time_per_char = silent_char_delay
	
	while time_accumulator >= time_per_char and current_char_index < full_text.length():
		time_accumulator -= time_per_char
		
		var current_char = full_text[current_char_index]
		current_char_index += 1
		visible_characters = current_char_index
		
		# 发送信号
		character_typed.emit(current_char)
		
		# 播放音效（标点符号不发音）
		if not _is_punctuation(current_char):
			_play_typing_sound(current_char)
		
		# 重置时间间隔为正常速度
		time_per_char = 1.0 / chars_per_second
	
	if current_char_index >= full_text.length():
		visible_characters = -1
		is_typing = false
		typing_finished.emit()

func _is_punctuation(character: String) -> bool:
	return character in [".", ",", "!", "?", ";", ":", "、", "，", "。", "！", "？", "；", "："]

func _play_typing_sound(character: String):
	if not audio_player or not typing_sound:
		return
	
	# 跳过特定字符
	if character == " " and not play_sound_on_space:
		return
	if character in ["\n", "\t"]:
		return
	
	# 播放原声，不改变音调
	audio_player.pitch_scale = 1.0
	audio_player.play()

# 其他功能方法...
func skip_typewriter():
	if is_typing:
		text = full_text
		visible_characters = -1
		current_char_index = full_text.length()
		is_typing = false
		typing_finished.emit()

func pause_typewriter():
	is_typing = false

func resume_typewriter():
	if current_char_index < full_text.length():
		is_typing = true

func set_volume(volume: float):
	sound_volume = clamp(volume, 0.0, 1.0)
	if audio_player:
		audio_player.volume_db = linear_to_db(sound_volume)

# 完全清除所有文本和状态
func clear_all():
	pages.clear()
	page_index = 0
	full_text = ""
	text = ""
	visible_characters = -1
	current_char_index = 0
	time_accumulator = 0.0
	is_typing = false
	skip_next_sound = false
