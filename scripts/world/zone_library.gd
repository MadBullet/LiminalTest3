class_name ZoneLibrary
extends RefCounted
## Coherent macro-zones of the library megastructure.

enum Zone { GRAND_HALL, STACKS, READING_ROOM, MAINTENANCE, CISTERN, VOID }

const DATA := {
	Zone.GRAND_HALL: {
		"name": "Большой зал", "subtitle": "Каталог не заканчивается",
		"height": 22.0, "floor": "concrete_floor", "wall": "concrete", "ceiling": "concrete",
		"fog": Color(0.32, 0.37, 0.36), "fog_density": 0.009,
		"ambient": Color(0.44, 0.47, 0.43), "ambient_energy": 0.55,
		"light": Color(0.88, 0.91, 0.82), "light_energy": 1.3,
		"hum": "amber",
	},
	Zone.STACKS: {
		"name": "Стеллажи", "subtitle": "Проходы между проходами",
		"height": 5.8, "floor": "carpet_red", "wall": "dark_wood", "ceiling": "ceiling_tile",
		"fog": Color(0.20, 0.23, 0.20), "fog_density": 0.026,
		"ambient": Color(0.30, 0.29, 0.25), "ambient_energy": 0.22,
		"light": Color(0.95, 0.86, 0.68), "light_energy": 1.05,
		"hum": "warm",
	},
	Zone.READING_ROOM: {
		"name": "Читальные залы", "subtitle": "Соблюдайте тишину",
		"height": 7.4, "floor": "carpet_red", "wall": "plaster_old", "ceiling": "ceiling_tile",
		"fog": Color(0.36, 0.33, 0.27), "fog_density": 0.016,
		"ambient": Color(0.48, 0.42, 0.34), "ambient_energy": 0.34,
		"light": Color(1.0, 0.78, 0.51), "light_energy": 0.95,
		"hum": "warm",
	},
	Zone.MAINTENANCE: {
		"name": "Служебный ярус", "subtitle": "Посторонним вход воспрещён",
		"height": 6.4, "floor": "concrete_floor", "wall": "concrete", "ceiling": "concrete",
		"fog": Color(0.27, 0.31, 0.32), "fog_density": 0.023,
		"ambient": Color(0.34, 0.38, 0.39), "ambient_energy": 0.24,
		"light": Color(0.74, 0.86, 0.92), "light_energy": 1.15,
		"hum": "cold",
	},
	Zone.CISTERN: {
		"name": "Нижняя цистерна", "subtitle": "Собрание продолжается внизу",
		"height": 8.0, "floor": "ceramic_tile", "wall": "concrete", "ceiling": "concrete",
		"fog": Color(0.10, 0.20, 0.23), "fog_density": 0.034,
		"ambient": Color(0.20, 0.31, 0.33), "ambient_energy": 0.2,
		"light": Color(0.57, 0.80, 0.84), "light_energy": 0.8,
		"hum": "cold",
	},
	Zone.VOID: {
		"name": "Неограниченное", "subtitle": "Не смотрите вниз",
		"height": 26.0, "floor": "concrete", "wall": "concrete", "ceiling": "concrete",
		"fog": Color(0.055, 0.075, 0.085), "fog_density": 0.02,
		"ambient": Color(0.16, 0.19, 0.22), "ambient_energy": 0.16,
		"light": Color(0.64, 0.74, 0.82), "light_energy": 0.7,
		"hum": "void",
	},
}

static var _zone_noise: FastNoiseLite
static var _detail_noise: FastNoiseLite
static var _sub_noise: FastNoiseLite
static var _seed := 0


static func configure(world_seed: int) -> void:
	_seed = world_seed
	_zone_noise = FastNoiseLite.new()
	_zone_noise.seed = world_seed ^ 0x51A7
	_zone_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_zone_noise.frequency = 0.0075
	_zone_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	_zone_noise.fractal_octaves = 3
	_detail_noise = FastNoiseLite.new()
	_detail_noise.seed = world_seed ^ 0x9E37
	_detail_noise.frequency = 0.021
	_detail_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_sub_noise = FastNoiseLite.new()
	_sub_noise.seed = world_seed ^ 0xC0FFEE
	_sub_noise.frequency = 0.013
	_sub_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	_sub_noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE


static func zone_at(world_x: float, world_z: float) -> int:
	if _zone_noise == null:
		configure(1337)
	# The entry court is always a grand hall so players get a readable landmark.
	if Vector2(world_x, world_z).length() < 30.0:
		return Zone.GRAND_HALL
	var n := _zone_noise.get_noise_2d(world_x, world_z) * 0.82 + _detail_noise.get_noise_2d(world_x, world_z) * 0.18
	if n < -0.40:
		return Zone.CISTERN
	if n < -0.17:
		return Zone.MAINTENANCE
	if n < 0.05:
		return Zone.STACKS
	if n < 0.25:
		return Zone.READING_ROOM
	if n < 0.48:
		return Zone.GRAND_HALL
	return Zone.VOID


static func subzone_at(world_x: float, world_z: float) -> float:
	if _sub_noise == null:
		configure(1337)
	return _sub_noise.get_noise_2d(world_x, world_z)


static func height_for(zone: int, sub: float) -> float:
	var base: float = DATA[zone]["height"]
	match zone:
		Zone.GRAND_HALL:
			return base + (4.0 if sub > 0.35 else 0.0)
		Zone.STACKS:
			return base + (1.4 if sub < -0.3 else 0.0)
		Zone.VOID:
			return base + absf(sub) * 10.0
		_:
			return base


static func data(zone: int) -> Dictionary:
	return DATA[zone]