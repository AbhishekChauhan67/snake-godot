extends Node2D
## Snake: everything is drawn with _draw() and every sound is made in code, so there are no asset files.
##
## Controls
##   Menu:      Up/Down (W/S) choose mode · Enter/Space start · M mute
##   In game:   Arrows / WASD move · P / Esc pause · M mute
##   Paused:    P / Esc resume · Q back to menu
##   Game over: Enter/Space play again · Esc back to menu

enum State { MENU, COUNTDOWN, PLAYING, PAUSED, OVER }
enum Mode { CLASSIC, WRAP, MAZE }

const MODE_NAMES := ["Classic", "Wrap-around", "Maze"]
const MODE_KEYS := ["classic", "wrap", "maze"]
const MODE_DESC := [
	"Walls are deadly.",
	"Pass through the walls and come out the other side.",
	"Walls are deadly, and there are barriers in the way.",
]

# Board
const CELL := 32
const COLS := 20
const ROWS := 20
const HUD_HEIGHT := 40

# Pacing
const START_INTERVAL := 0.15
const MIN_INTERVAL := 0.055
const SPEEDUP_PER_FOOD := 0.004
const COUNT_STEP := 0.6            # seconds per countdown number
const FOODS_PER_BONUS := 5         # a golden apple appears after this many regular foods
const BONUS_DURATION := 6.0
const BONUS_POINTS := 5

# Colours
const COLOR_BG := Color("1e1e2e")
const COLOR_GRID := Color("24243a")
const COLOR_HUD := Color("181825")
const COLOR_HEAD := Color("a6e3a1")
const COLOR_BODY := Color("40a02b")
const COLOR_TAIL := Color("1f5f1a")
const COLOR_FOOD := Color("f38ba8")
const COLOR_BONUS := Color("f9e2af")
const COLOR_WALL := Color("6c7086")
const COLOR_TEXT := Color("cdd6f4")
const COLOR_DIM := Color("7f849c")
const COLOR_ACCENT := Color("89b4fa")

const SAVE_PATH := "user://snake.cfg"
const MIX_RATE := 22050

var state := State.MENU
var mode := Mode.CLASSIC
var menu_index := 0

var snake: Array[Vector2i] = []
var direction := Vector2i.RIGHT
var queued_dirs: Array[Vector2i] = []   # buffered turns so fast taps aren't lost
var food := Vector2i.ZERO
var obstacles: Array[Vector2i] = []
var score := 0
var foods_eaten := 0
var best_scores := {}                    # mode key -> best score
var new_best := false
var step_timer := 0.0
var step_interval := START_INTERVAL
var countdown := 0.0
var last_count_shown := 0

var bonus_active := false
var bonus_pos := Vector2i.ZERO
var bonus_time := 0.0

# Effects
var time := 0.0
var shake := 0.0
var particles: Array[Dictionary] = []
var floaters: Array[Dictionary] = []

# Audio
var muted := false
var sounds := {}
var players: Array[AudioStreamPlayer] = []
var next_player := 0

var font: Font


func _ready() -> void:
	font = ThemeDB.fallback_font
	_load_settings()
	_build_sounds()
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)


# ---------------------------------------------------------------- game flow

func _start_game() -> void:
	mode = menu_index as Mode
	var mid := Vector2i(COLS / 2, ROWS / 2)
	snake = [mid, mid - Vector2i(1, 0), mid - Vector2i(2, 0)]
	direction = Vector2i.RIGHT
	queued_dirs.clear()
	score = 0
	foods_eaten = 0
	new_best = false
	step_interval = START_INTERVAL
	step_timer = 0.0
	bonus_active = false
	particles.clear()
	floaters.clear()
	_build_obstacles()
	food = _random_free_cell()
	countdown = COUNT_STEP * 3
	last_count_shown = 0
	state = State.COUNTDOWN


func _build_obstacles() -> void:
	obstacles.clear()
	if mode != Mode.MAZE:
		return
	# Two horizontal bars and two short vertical stubs. You can always get around them.
	for x in range(5, 15):
		obstacles.append(Vector2i(x, 4))
		obstacles.append(Vector2i(x, 15))
	for y in range(7, 13):
		if y == 10:
			continue  # leave the starting row open
		obstacles.append(Vector2i(2, y))
		obstacles.append(Vector2i(COLS - 3, y))


func _random_free_cell() -> Vector2i:
	var free_cells: Array[Vector2i] = []
	for x in COLS:
		for y in ROWS:
			var c := Vector2i(x, y)
			if snake.has(c) or obstacles.has(c) or c == food:
				continue
			if bonus_active and c == bonus_pos:
				continue
			free_cells.append(c)
	if free_cells.is_empty():
		return Vector2i(-1, -1)
	return free_cells.pick_random()


func _step() -> void:
	if not queued_dirs.is_empty():
		direction = queued_dirs.pop_front()
		_play("turn")

	var new_head: Vector2i = snake[0] + direction
	if mode == Mode.WRAP:
		new_head = Vector2i(posmod(new_head.x, COLS), posmod(new_head.y, ROWS))
	elif new_head.x < 0 or new_head.x >= COLS or new_head.y < 0 or new_head.y >= ROWS:
		_end_game()
		return

	var eats_food := new_head == food
	var eats_bonus := bonus_active and new_head == bonus_pos
	var grows := eats_food or eats_bonus

	# The tail moves out of the way this step unless the snake grows.
	var body := snake if grows else snake.slice(0, snake.size() - 1)
	if body.has(new_head) or obstacles.has(new_head):
		_end_game()
		return

	snake.push_front(new_head)
	if not grows:
		snake.pop_back()

	if eats_food:
		score += 1
		foods_eaten += 1
		step_interval = maxf(MIN_INTERVAL, step_interval - SPEEDUP_PER_FOOD)
		_burst(new_head, COLOR_FOOD, 14)
		_float_text(new_head, "+1", COLOR_FOOD)
		_play("eat", 1.0 + minf(score, 30) * 0.02)   # pitch rises as you grow
		food = _random_free_cell()
		if food.x < 0:
			_end_game()   # board is full: you win
			return
		if foods_eaten % FOODS_PER_BONUS == 0 and not bonus_active:
			_spawn_bonus()

	if eats_bonus:
		score += BONUS_POINTS
		bonus_active = false
		_burst(new_head, COLOR_BONUS, 26)
		_float_text(new_head, "+%d" % BONUS_POINTS, COLOR_BONUS)
		_play("bonus")
		shake = 4.0


func _spawn_bonus() -> void:
	var c := _random_free_cell()
	if c.x < 0:
		return
	bonus_pos = c
	bonus_active = true
	bonus_time = BONUS_DURATION
	_play("bonus_spawn")


func _end_game() -> void:
	state = State.OVER
	shake = 12.0
	_burst(snake[0], Color("f38ba8"), 30)
	_play("die")
	var key: String = MODE_KEYS[mode]
	if score > best_scores.get(key, 0):
		best_scores[key] = score
		new_best = score > 0
		_save_settings()
		if new_best:
			get_tree().create_timer(0.55).timeout.connect(_play.bind("highscore"))


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var key: int = event.keycode

	if key == KEY_M:
		muted = not muted
		_save_settings()
		return

	match state:
		State.MENU:
			match key:
				KEY_UP, KEY_W:
					menu_index = posmod(menu_index - 1, MODE_NAMES.size())
					_play("select")
				KEY_DOWN, KEY_S:
					menu_index = posmod(menu_index + 1, MODE_NAMES.size())
					_play("select")
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					_start_game()
		State.COUNTDOWN, State.PLAYING:
			if key in [KEY_P, KEY_ESCAPE] and state == State.PLAYING:
				state = State.PAUSED
				_play("select")
			else:
				_queue_direction(key)
		State.PAUSED:
			if key in [KEY_P, KEY_ESCAPE]:
				state = State.PLAYING
				_play("select")
			elif key == KEY_Q:
				state = State.MENU
		State.OVER:
			if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_start_game()
			elif key == KEY_ESCAPE:
				state = State.MENU


func _queue_direction(key: int) -> void:
	var new_dir := Vector2i.ZERO
	match key:
		KEY_UP, KEY_W: new_dir = Vector2i.UP
		KEY_DOWN, KEY_S: new_dir = Vector2i.DOWN
		KEY_LEFT, KEY_A: new_dir = Vector2i.LEFT
		KEY_RIGHT, KEY_D: new_dir = Vector2i.RIGHT
	if new_dir == Vector2i.ZERO:
		return
	# Compare with the last buffered turn so the snake can never reverse into itself.
	var last: Vector2i = queued_dirs.back() if not queued_dirs.is_empty() else direction
	if new_dir != last and new_dir != -last and queued_dirs.size() < 3:
		queued_dirs.append(new_dir)


# ---------------------------------------------------------------- update

func _process(delta: float) -> void:
	time += delta
	if state != State.PAUSED:
		_update_effects(delta)

	match state:
		State.COUNTDOWN:
			countdown -= delta
			var n := int(ceil(countdown / COUNT_STEP))
			if n != last_count_shown and n > 0:
				last_count_shown = n
				_play("tick")
			if countdown <= 0.0:
				state = State.PLAYING
				_play("go")
				_float_text(snake[0], "GO!", COLOR_ACCENT)
		State.PLAYING:
			if bonus_active:
				bonus_time -= delta
				if bonus_time <= 0.0:
					bonus_active = false
					_burst(bonus_pos, COLOR_DIM, 8)
			step_timer += delta
			while step_timer >= step_interval and state == State.PLAYING:
				step_timer -= step_interval
				_step()

	queue_redraw()


func _update_effects(delta: float) -> void:
	for p in particles:
		p.pos += p.vel * delta
		p.vel *= 1.0 - 4.0 * delta
		p.life -= delta
	particles = particles.filter(func(p): return p.life > 0.0)

	for f in floaters:
		f.pos.y -= 45.0 * delta
		f.life -= delta
	floaters = floaters.filter(func(f): return f.life > 0.0)

	if shake > 0.0:
		position = Vector2(randf_range(-shake, shake), randf_range(-shake, shake))
		shake = move_toward(shake, 0.0, delta * 40.0)
	else:
		position = Vector2.ZERO


func _cell_center(c: Vector2i) -> Vector2:
	return Vector2(0, HUD_HEIGHT) + (Vector2(c) + Vector2(0.5, 0.5)) * CELL


func _burst(cell: Vector2i, color: Color, count: int) -> void:
	var center := _cell_center(cell)
	for i in count:
		var life := randf_range(0.4, 0.8)
		particles.append({
			"pos": center,
			"vel": Vector2.from_angle(randf() * TAU) * randf_range(60.0, 220.0),
			"life": life,
			"max": life,
			"color": color,
		})


func _float_text(cell: Vector2i, text: String, color: Color) -> void:
	floaters.append({"pos": _cell_center(cell) - Vector2(0, 12), "text": text, "color": color, "life": 0.8})


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var origin := Vector2(0, HUD_HEIGHT)
	var w := COLS * CELL
	var h := ROWS * CELL

	# Board
	draw_rect(Rect2(origin, Vector2(w, h)), COLOR_BG)
	for x in COLS:
		for y in ROWS:
			if (x + y) % 2 == 0:
				draw_rect(Rect2(origin + Vector2(x, y) * CELL, Vector2(CELL, CELL)), COLOR_GRID)

	if state == State.MENU:
		_draw_hud(w)
		_draw_menu(w, h)
		return

	# In wrap mode, show a dashed border to say the edges are open.
	if mode == Mode.WRAP:
		var dash_color := Color(COLOR_ACCENT, 0.35 + 0.15 * sin(time * 3.0))
		draw_dashed_line(origin, origin + Vector2(w, 0), dash_color, 2, 8)
		draw_dashed_line(origin + Vector2(0, h - 1), origin + Vector2(w, h - 1), dash_color, 2, 8)
		draw_dashed_line(origin, origin + Vector2(0, h), dash_color, 2, 8)
		draw_dashed_line(origin + Vector2(w - 1, 0), origin + Vector2(w - 1, h), dash_color, 2, 8)

	for o in obstacles:
		var r := Rect2(origin + Vector2(o) * CELL, Vector2(CELL, CELL)).grow(-1)
		draw_rect(r, COLOR_WALL)
		draw_rect(r.grow(-6), COLOR_WALL.darkened(0.25))

	# Food (pulsing apple with a leaf)
	if food.x >= 0:
		var fc := _cell_center(food)
		var pulse := 1.0 + 0.08 * sin(time * 6.0)
		draw_circle(fc, CELL * 0.36 * pulse, COLOR_FOOD)
		draw_circle(fc + Vector2(-4, -4), CELL * 0.1, Color(1, 1, 1, 0.35))
		draw_line(fc + Vector2(0, -CELL * 0.3), fc + Vector2(4, -CELL * 0.45), Color("a6e3a1"), 3)

	# Golden bonus apple: spins, then blinks when it is about to vanish.
	if bonus_active and (bonus_time > 2.0 or fmod(time, 0.25) < 0.15):
		var bc := _cell_center(bonus_pos)
		var radius := CELL * 0.42
		var pts := PackedVector2Array()
		for i in 10:
			var r := radius if i % 2 == 0 else radius * 0.5
			pts.append(bc + Vector2.from_angle(time * 2.0 + i * TAU / 10.0 - PI / 2) * r)
		draw_colored_polygon(pts, COLOR_BONUS)
		draw_circle(bc, CELL * 0.6, Color(COLOR_BONUS, 0.12 + 0.08 * sin(time * 8.0)))

	_draw_snake(origin)

	# Particles and floating score text
	for p in particles:
		var a: float = p.life / p.max
		draw_circle(p.pos, 1.5 + 3.0 * a, Color(p.color, a))
	for f in floaters:
		var a2: float = clampf(f.life / 0.5, 0.0, 1.0)
		draw_string(font, f.pos - Vector2(40, 0), f.text, HORIZONTAL_ALIGNMENT_CENTER, 80, 20, Color(f.color, a2))

	_draw_hud(w)

	match state:
		State.COUNTDOWN:
			var n := int(ceil(countdown / COUNT_STEP))
			var frac := fmod(countdown, COUNT_STEP) / COUNT_STEP
			var size := int(60 + 40 * frac)
			draw_string(font, Vector2(0, HUD_HEIGHT + h / 2.0 + size * 0.35), str(n),
				HORIZONTAL_ALIGNMENT_CENTER, w, size, Color(COLOR_TEXT, 0.4 + 0.6 * frac))
		State.PAUSED:
			_draw_overlay(w, h, "PAUSED", ["P / Esc to resume", "Q to quit to menu"])
		State.OVER:
			var lines := ["Score: %d   ·   Length: %d" % [score, snake.size()]]
			if new_best:
				lines.append("NEW BEST SCORE!")
			lines.append("Enter / Space to play again   ·   Esc for menu")
			_draw_overlay(w, h, "GAME OVER", lines)


func _draw_snake(origin: Vector2) -> void:
	var n := snake.size()
	# Draw from tail to head so the head is drawn on top.
	for i in range(n - 1, -1, -1):
		var col := COLOR_HEAD if i == 0 else COLOR_BODY.lerp(COLOR_TAIL, float(i) / maxf(1.0, n - 1))
		if state == State.OVER:
			col = col.lerp(Color("585b70"), 0.6)
		var cell := snake[i]
		draw_rect(Rect2(origin + Vector2(cell) * CELL, Vector2(CELL, CELL)).grow(-3), col)
		# Join this segment to the one ahead of it so the body looks continuous.
		if i > 0:
			var ahead := snake[i - 1]
			var d := ahead - cell
			if absi(d.x) + absi(d.y) == 1:   # skip joins across a wrapped edge
				var top_left := Vector2(mini(cell.x, ahead.x), mini(cell.y, ahead.y))
				var size := Vector2(CELL * (1 + absi(d.x)), CELL * (1 + absi(d.y)))
				draw_rect(Rect2(origin + top_left * CELL, size).grow(-3), col)

	# Eyes look the way the snake is heading.
	var c := _cell_center(snake[0])
	var fwd := Vector2(direction) * CELL * 0.15
	var side := Vector2(-direction.y, direction.x) * CELL * 0.2
	for s in [1, -1]:
		draw_circle(c + fwd + side * s, 5.0, Color.WHITE)
		draw_circle(c + fwd * 1.6 + side * s, 2.5, Color.BLACK)
	if state == State.OVER:
		for s in [1, -1]:
			var e: Vector2 = c + fwd + side * s
			draw_line(e - Vector2(4, 4), e + Vector2(4, 4), Color.BLACK, 2)
			draw_line(e - Vector2(4, -4), e + Vector2(4, -4), Color.BLACK, 2)


func _draw_hud(w: int) -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, HUD_HEIGHT)), COLOR_HUD)
	var key: String = MODE_KEYS[mode if state != State.MENU else menu_index]
	if state == State.MENU:
		draw_string(font, Vector2(12, 27), "SNAKE", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, COLOR_ACCENT)
	else:
		draw_string(font, Vector2(12, 27), "Score: %d" % score, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, COLOR_TEXT)
		var level := 1 + int((START_INTERVAL - step_interval) / SPEEDUP_PER_FOOD / 5.0 + 0.001)
		draw_string(font, Vector2(0, 27), "%s · Speed %d" % [MODE_NAMES[mode], level],
			HORIZONTAL_ALIGNMENT_CENTER, w, 16, COLOR_DIM)
	var mute_tag := "  [muted]" if muted else ""
	draw_string(font, Vector2(0, 27), "Best: %d%s" % [best_scores.get(key, 0), mute_tag],
		HORIZONTAL_ALIGNMENT_RIGHT, w - 12, 20, COLOR_TEXT)

	# Time bar for the golden apple
	if bonus_active and state != State.MENU:
		var frac := clampf(bonus_time / BONUS_DURATION, 0.0, 1.0)
		draw_rect(Rect2(0, HUD_HEIGHT - 4, w * frac, 4), COLOR_BONUS)


func _draw_menu(w: int, h: int) -> void:
	draw_rect(Rect2(Vector2(0, HUD_HEIGHT), Vector2(w, h)), Color(0, 0, 0, 0.45))
	var y := HUD_HEIGHT + 130.0
	var bob := sin(time * 2.0) * 4.0
	draw_string(font, Vector2(0, y + bob), "S N A K E", HORIZONTAL_ALIGNMENT_CENTER, w, 64, COLOR_HEAD)
	y += 80
	for i in MODE_NAMES.size():
		var selected := i == menu_index
		var row := Rect2(w / 2.0 - 160, y + i * 56 - 30, 320, 44)
		if selected:
			draw_rect(row, Color(COLOR_ACCENT, 0.18))
			draw_rect(row, COLOR_ACCENT, false, 2)
		var label := "%s    best %d" % [MODE_NAMES[i], best_scores.get(MODE_KEYS[i], 0)]
		draw_string(font, Vector2(0, y + i * 56), label, HORIZONTAL_ALIGNMENT_CENTER, w, 24,
			COLOR_TEXT if selected else COLOR_DIM)
	y += MODE_NAMES.size() * 56 + 10
	draw_string(font, Vector2(0, y), MODE_DESC[menu_index], HORIZONTAL_ALIGNMENT_CENTER, w, 16, COLOR_TEXT)
	y += 60
	var help := [
		"Up / Down to choose a mode   ·   Enter to start",
		"Arrows or WASD to move   ·   P to pause   ·   M to mute",
		"Golden apples are worth %d points. Grab them before they vanish!" % BONUS_POINTS,
	]
	for line in help:
		draw_string(font, Vector2(0, y), line, HORIZONTAL_ALIGNMENT_CENTER, w, 15, COLOR_DIM)
		y += 26


func _draw_overlay(w: int, h: int, title: String, lines: Array) -> void:
	draw_rect(Rect2(Vector2(0, HUD_HEIGHT), Vector2(w, h)), Color(0, 0, 0, 0.6))
	var y := HUD_HEIGHT + h / 2.0 - 20
	draw_string(font, Vector2(0, y), title, HORIZONTAL_ALIGNMENT_CENTER, w, 52, COLOR_TEXT)
	y += 44
	for line in lines:
		var color := COLOR_BONUS if line == "NEW BEST SCORE!" else COLOR_TEXT
		draw_string(font, Vector2(0, y), line, HORIZONTAL_ALIGNMENT_CENTER, w, 18, color)
		y += 30


# ---------------------------------------------------------------- audio

func _build_sounds() -> void:
	# Each segment is [start Hz, end Hz, seconds, wave].
	sounds = {
		"eat": _synth([[520, 900, 0.08, "square"]], 0.22),
		"bonus": _synth([[660, 660, 0.06, "square"], [880, 880, 0.06, "square"], [1320, 1320, 0.14, "square"]], 0.22),
		"bonus_spawn": _synth([[1000, 1600, 0.07, "sine"], [1600, 1000, 0.07, "sine"]], 0.3),
		"turn": _synth([[320, 240, 0.025, "tri"]], 0.18),
		"die": _synth([[0, 0, 0.1, "noise"], [320, 50, 0.55, "square"]], 0.28),
		"tick": _synth([[440, 440, 0.09, "sine"]], 0.4),
		"go": _synth([[880, 880, 0.22, "sine"]], 0.4),
		"select": _synth([[600, 700, 0.04, "tri"]], 0.3),
		"highscore": _synth([[523, 523, 0.1, "square"], [659, 659, 0.1, "square"],
			[784, 784, 0.1, "square"], [1047, 1047, 0.3, "square"]], 0.2),
	}


func _synth(segments: Array, volume: float) -> AudioStreamWAV:
	var total := 0
	for seg in segments:
		total += int(seg[2] * MIX_RATE)
	var data := PackedByteArray()
	data.resize(total * 2)

	var idx := 0
	var phase := 0.0
	for seg in segments:
		var f0: float = seg[0]
		var f1: float = seg[1]
		var n := int(seg[2] * MIX_RATE)
		var wave: String = seg[3]
		for i in n:
			var t := float(i) / n
			phase = fmod(phase + lerpf(f0, f1, t) / MIX_RATE, 1.0)
			var s := 0.0
			match wave:
				"square": s = 1.0 if phase < 0.5 else -1.0
				"tri": s = 1.0 - 4.0 * absf(phase - 0.5)
				"noise": s = randf_range(-1.0, 1.0)
				_: s = sin(phase * TAU)
			# Quick fade-in, then a linear fade-out, to avoid clicks.
			var env := minf(1.0, i / (0.004 * MIX_RATE)) * (1.0 - t)
			data.encode_s16(idx * 2, int(clampf(s * env * volume, -1.0, 1.0) * 32767.0))
			idx += 1

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream


func _play(sound_name: String, pitch := 1.0) -> void:
	if muted or not sounds.has(sound_name):
		return
	var p := players[next_player]
	next_player = (next_player + 1) % players.size()
	p.stream = sounds[sound_name]
	p.pitch_scale = pitch
	p.play()


# ---------------------------------------------------------------- save data

func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		# Carry over the best score from the first version of the game.
		var old := FileAccess.open("user://snake_highscore.save", FileAccess.READ)
		if old:
			best_scores["classic"] = old.get_32()
		return
	for key in MODE_KEYS:
		best_scores[key] = cfg.get_value("best", key, 0)
	muted = cfg.get_value("settings", "muted", false)


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	for key in best_scores:
		cfg.set_value("best", key, best_scores[key])
	cfg.set_value("settings", "muted", muted)
	cfg.save(SAVE_PATH)
