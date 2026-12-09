// Godot host for the unmodified mGBA libretro core. mGBA is MPL-2.0.
// This host does not replace the game's event interpreter or map renderer.
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <dlfcn.h>
#include <string>
#include <vector>
#include "libretro.h"

using namespace godot;

class GbaCore : public RefCounted {
	GDCLASS(GbaCore, RefCounted)
	static GbaCore *active;
	void *library = nullptr;
	bool loaded = false;
	bool initialized = false;
	unsigned pixel_format = RETRO_PIXEL_FORMAT_0RGB1555;
	uint16_t buttons = 0;
	unsigned width = 240, height = 160;
	std::string directory, rom_path;
	PackedByteArray rom, pixels;
	std::vector<float> audio;
	double sample_rate = 32768.0;
	double fps = 59.727500569606;
	std::vector<retro_memory_descriptor> memory_maps;

	void (*retro_init)() = nullptr;
	void (*retro_deinit)() = nullptr;
	void (*retro_run)() = nullptr;
	void (*retro_reset)() = nullptr;
	void (*retro_set_environment)(retro_environment_t) = nullptr;
	void (*retro_set_video_refresh)(retro_video_refresh_t) = nullptr;
	void (*retro_set_audio_sample)(retro_audio_sample_t) = nullptr;
	void (*retro_set_audio_sample_batch)(retro_audio_sample_batch_t) = nullptr;
	void (*retro_set_input_poll)(retro_input_poll_t) = nullptr;
	void (*retro_set_input_state)(retro_input_state_t) = nullptr;
	void (*retro_get_system_info)(retro_system_info *) = nullptr;
	bool (*retro_load_game)(const retro_game_info *) = nullptr;
	void (*retro_unload_game)() = nullptr;
	void (*retro_get_system_av_info)(retro_system_av_info *) = nullptr;
	void *(*retro_get_memory_data)(unsigned) = nullptr;
	size_t (*retro_get_memory_size)(unsigned) = nullptr;
	size_t (*retro_serialize_size)() = nullptr;
	bool (*retro_serialize)(void *, size_t) = nullptr;
	bool (*retro_unserialize)(const void *, size_t) = nullptr;

	static bool environment(unsigned cmd, void *data) {
		if (!active) return false;
		switch (cmd) {
			case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
				active->pixel_format = *static_cast<unsigned *>(data);
				return active->pixel_format <= RETRO_PIXEL_FORMAT_RGB565;
			case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
			case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
				*static_cast<const char **>(data) = active->directory.c_str();
				return true;
			case RETRO_ENVIRONMENT_GET_CAN_DUPE:
				*static_cast<bool *>(data) = true;
				return true;
			case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
				*static_cast<bool *>(data) = false;
				return true;
			case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
				return true;
			case RETRO_ENVIRONMENT_SET_MEMORY_MAPS: {
				const auto *map = static_cast<const retro_memory_map *>(data);
				if (!map || !map->descriptors) return false;
				active->memory_maps.assign(map->descriptors, map->descriptors + map->num_descriptors);
				return true;
			}
			case RETRO_ENVIRONMENT_GET_LANGUAGE:
				*static_cast<unsigned *>(data) = RETRO_LANGUAGE_ENGLISH;
				return true;
			case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
			case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
			case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
			case RETRO_ENVIRONMENT_SET_VARIABLES:
			case RETRO_ENVIRONMENT_SET_MESSAGE:
				return true;
			case RETRO_ENVIRONMENT_GET_VARIABLE: {
				auto *v = static_cast<retro_variable *>(data);
				if (!v || !v->key) return false;
				// No color correction, frameskip or blending: preserve original pixels.
				if (!std::strcmp(v->key, "mgba_color_correction")) v->value = "OFF";
				else if (!std::strcmp(v->key, "mgba_interframe_blending")) v->value = "OFF";
				else if (!std::strcmp(v->key, "mgba_frameskip")) v->value = "disabled";
				else if (!std::strcmp(v->key, "mgba_use_bios")) v->value = "OFF";
				else if (!std::strcmp(v->key, "mgba_skip_bios")) v->value = "ON";
				else { v->value = nullptr; return false; }
				return true;
			}
			default: return false;
		}
	}

	static void video(const void *data, unsigned w, unsigned h, size_t pitch) {
		if (!active || !data || data == RETRO_HW_FRAME_BUFFER_VALID) return;
		active->width = w;
		active->height = h;
		active->pixels.resize(static_cast<int64_t>(w) * h * 4);
		auto *out = active->pixels.ptrw();
		for (unsigned y = 0; y < h; ++y) {
			const auto *row = static_cast<const uint8_t *>(data) + y * pitch;
			for (unsigned x = 0; x < w; ++x) {
				uint8_t r, g, b;
				if (active->pixel_format == RETRO_PIXEL_FORMAT_XRGB8888) {
					uint32_t p; std::memcpy(&p, row + x * 4, 4);
					r = (p >> 16) & 255; g = (p >> 8) & 255; b = p & 255;
				} else {
					uint16_t p; std::memcpy(&p, row + x * 2, 2);
					if (active->pixel_format == RETRO_PIXEL_FORMAT_RGB565) {
						r = ((p >> 11) & 31) * 255 / 31;
						g = ((p >> 5) & 63) * 255 / 63;
						b = (p & 31) * 255 / 31;
					} else {
						r = ((p >> 10) & 31) * 255 / 31;
						g = ((p >> 5) & 31) * 255 / 31;
						b = (p & 31) * 255 / 31;
					}
				}
				const size_t o = (static_cast<size_t>(y) * w + x) * 4;
				out[o] = r; out[o + 1] = g; out[o + 2] = b; out[o + 3] = 255;
			}
		}
	}
	static size_t audio_batch(const int16_t *data, size_t frames) {
		if (!active) return frames;
		for (size_t i = 0; i < frames * 2; ++i) active->audio.push_back(data[i] / 32768.0f);
		return frames;
	}
	static void audio_sample(int16_t left, int16_t right) {
		int16_t samples[2] = {left, right}; audio_batch(samples, 1);
	}
	static void input_poll() {}
	static int16_t input_state(unsigned port, unsigned device, unsigned, unsigned id) {
		if (!active || port != 0 || device != RETRO_DEVICE_JOYPAD) return 0;
		if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return active->buttons;
		return id < 16 && (active->buttons & (1u << id)) ? 1 : 0;
	}

protected:
	static void _bind_methods() {
		ClassDB::bind_method(D_METHOD("open", "core_path", "rom_bytes", "rom_filename", "save_directory"), &GbaCore::open);
		ClassDB::bind_method(D_METHOD("close"), &GbaCore::close);
		ClassDB::bind_method(D_METHOD("run_frames", "buttons", "count"), &GbaCore::run_frames);
		ClassDB::bind_method(D_METHOD("get_frame"), &GbaCore::get_frame);
		ClassDB::bind_method(D_METHOD("take_audio"), &GbaCore::take_audio);
		ClassDB::bind_method(D_METHOD("get_sample_rate"), &GbaCore::get_sample_rate);
		ClassDB::bind_method(D_METHOD("get_fps"), &GbaCore::get_fps);
		ClassDB::bind_method(D_METHOD("get_core_version"), &GbaCore::get_core_version);
		ClassDB::bind_method(D_METHOD("get_save_ram"), &GbaCore::get_save_ram);
		ClassDB::bind_method(D_METHOD("restore_save_ram", "bytes"), &GbaCore::restore_save_ram);
		ClassDB::bind_method(D_METHOD("save_state"), &GbaCore::save_state);
		ClassDB::bind_method(D_METHOD("load_state", "bytes"), &GbaCore::load_state);
		ClassDB::bind_method(D_METHOD("get_system_ram"), &GbaCore::get_system_ram);
		ClassDB::bind_method(D_METHOD("read_memory", "address", "length"), &GbaCore::read_memory);
		ClassDB::bind_method(D_METHOD("write_memory_if", "address", "expected", "replacement"), &GbaCore::write_memory_if);
		ClassDB::bind_method(D_METHOD("apply_memory_transaction", "writes"), &GbaCore::apply_memory_transaction);
		ClassDB::bind_method(D_METHOD("reset"), &GbaCore::reset);
	}

public:
	String open(String path, PackedByteArray bytes, String filename, String save_directory) {
		close();
		if (active) return "Only one GBA core can be active.";
		library = dlopen(path.utf8().get_data(), RTLD_NOW | RTLD_LOCAL);
		if (!library) return String("Unable to load mGBA: ") + String(dlerror());
		#define LOAD(name) name = reinterpret_cast<decltype(name)>(dlsym(library, #name)); if (!name) { close(); return String("Missing core symbol: " #name); }
		LOAD(retro_init) LOAD(retro_deinit) LOAD(retro_run) LOAD(retro_reset)
		LOAD(retro_set_environment) LOAD(retro_set_video_refresh) LOAD(retro_set_audio_sample)
		LOAD(retro_set_audio_sample_batch) LOAD(retro_set_input_poll) LOAD(retro_set_input_state)
		LOAD(retro_get_system_info)
		LOAD(retro_load_game) LOAD(retro_unload_game) LOAD(retro_get_system_av_info)
		LOAD(retro_get_memory_data) LOAD(retro_get_memory_size)
		LOAD(retro_serialize_size) LOAD(retro_serialize) LOAD(retro_unserialize)
		#undef LOAD
		active = this;
		directory = save_directory.utf8().get_data();
		rom_path = filename.utf8().get_data();
		rom = bytes;
		retro_set_environment(environment);
		retro_set_video_refresh(video);
		retro_set_audio_sample(audio_sample);
		retro_set_audio_sample_batch(audio_batch);
		retro_set_input_poll(input_poll);
		retro_set_input_state(input_state);
		retro_init();
		initialized = true;
		retro_game_info info = {rom_path.c_str(), rom.ptr(), static_cast<size_t>(rom.size()), nullptr};
		if (!retro_load_game(&info)) { close(); return "mGBA rejected the ROM."; }
		loaded = true;
		retro_system_av_info av{};
		retro_get_system_av_info(&av);
		sample_rate = av.timing.sample_rate;
		fps = av.timing.fps;
		return "";
	}
	void close() {
		if (loaded && retro_unload_game) retro_unload_game();
		loaded = false;
		if (initialized && retro_deinit) retro_deinit();
		initialized = false;
		if (active == this) active = nullptr;
		if (library) dlclose(library);
		library = nullptr;
		audio.clear(); pixels.clear(); rom.clear();
		memory_maps.clear();
	}
	void run_frames(int keys, int count) {
		if (!loaded) return;
		buttons = static_cast<uint16_t>(keys);
		for (int i = 0; i < std::clamp(count, 0, 120); ++i) retro_run();
	}
	PackedByteArray get_frame() const { return pixels; }
	PackedVector2Array take_audio() {
		PackedVector2Array result;
		result.resize(audio.size() / 2);
		for (int64_t i = 0; i < result.size(); ++i) result.set(i, Vector2(audio[i * 2], audio[i * 2 + 1]));
		audio.clear();
		return result;
	}
	double get_sample_rate() const { return sample_rate; }
	double get_fps() const { return fps; }
	String get_core_version() const {
		if (!loaded) return "";
		retro_system_info info{}; retro_get_system_info(&info);
		return String(info.library_name ? info.library_name : "") + " " + String(info.library_version ? info.library_version : "");
	}
	PackedByteArray memory(unsigned id) const {
		PackedByteArray result;
		if (!loaded) return result;
		void *data = retro_get_memory_data(id);
		size_t size = retro_get_memory_size(id);
		if (data && size) { result.resize(size); std::memcpy(result.ptrw(), data, size); }
		return result;
	}
	PackedByteArray get_save_ram() const { return memory(RETRO_MEMORY_SAVE_RAM); }
	PackedByteArray get_system_ram() const { return read_memory(0x02000000, 0x40000); }
	uint8_t *mapped_pointer(uint32_t address, size_t size, bool writable) const {
		if (!loaded || !size) return nullptr;
		const uint64_t end = static_cast<uint64_t>(address) + size;
		// Gameplay extensions may alter working RAM only. ROM, save buffers,
		// I/O registers and graphics remain owned by the emulator.
		if (writable && !((address >= 0x02000000 && end <= 0x02040000) ||
				(address >= 0x03000000 && end <= 0x03008000))) return nullptr;
		for (const auto &descriptor : memory_maps) {
			if (!descriptor.ptr || (writable && (descriptor.flags & RETRO_MEMDESC_CONST))) continue;
			if (address >= descriptor.start && end <= descriptor.start + descriptor.len && !descriptor.disconnect) {
				return static_cast<uint8_t *>(descriptor.ptr) + descriptor.offset + (address - descriptor.start);
			}
		}
		return nullptr;
	}
	PackedByteArray read_memory(int64_t address, int64_t length) const {
		PackedByteArray bytes;
		if (address < 0 || address > UINT32_MAX || length <= 0 || length > 0x02000000) return bytes;
		auto *source = mapped_pointer(static_cast<uint32_t>(address), static_cast<size_t>(length), false);
		if (!source) return bytes;
		bytes.resize(length); std::memcpy(bytes.ptrw(), source, length);
		return bytes;
	}
	bool write_memory_if(int64_t address, PackedByteArray expected, PackedByteArray replacement) {
		if (address < 0 || address > UINT32_MAX || expected.is_empty() || expected.size() != replacement.size()) return false;
		auto *target = mapped_pointer(static_cast<uint32_t>(address), expected.size(), true);
		if (!target || std::memcmp(target, expected.ptr(), expected.size())) return false;
		std::memcpy(target, replacement.ptr(), replacement.size());
		return true;
	}
	bool apply_memory_transaction(Array writes) {
		if (writes.is_empty() || writes.size() > 512) return false;
		struct Write { uint8_t *target; PackedByteArray expected, replacement; };
		std::vector<Write> checked;
		for (int64_t i = 0; i < writes.size(); ++i) {
			if (writes[i].get_type() != Variant::DICTIONARY) return false;
			Dictionary write = writes[i];
			if (!write.has("address") || !write.has("before") || !write.has("after")) return false;
			int64_t address = write["address"];
			PackedByteArray before = write["before"], after = write["after"];
			if (address < 0 || address > UINT32_MAX || before.is_empty() || before.size() != after.size()) return false;
			auto *target = mapped_pointer(address, before.size(), true);
			if (!target || std::memcmp(target, before.ptr(), before.size())) return false;
			for (const auto &other : checked) {
				if (target < other.target + other.expected.size() && other.target < target + before.size()) return false;
			}
			checked.push_back({target, before, after});
		}
		// Validate the entire transaction before mutating any inventory or stat.
		for (const auto &write : checked) std::memcpy(write.target, write.replacement.ptr(), write.replacement.size());
		return true;
	}
	bool restore_save_ram(PackedByteArray data) {
		if (!loaded) return false;
		size_t capacity = retro_get_memory_size(RETRO_MEMORY_SAVE_RAM);
		// Before the first EEPROM access, libretro reports its 128KiB detection
		// buffer. SC2's actual EEPROM is 8KiB. Restore it before the first frame;
		// waiting for detection makes the game's title already see an empty save.
		if (data.size() != static_cast<int64_t>(capacity) && !(capacity == 0x20000 && data.size() == 0x2000)) return false;
		void *target = retro_get_memory_data(RETRO_MEMORY_SAVE_RAM);
		if (!target) return false;
		std::memcpy(target, data.ptr(), data.size()); return true;
	}
	PackedByteArray save_state() const {
		PackedByteArray result;
		if (!loaded) return result;
		result.resize(retro_serialize_size());
		if (!retro_serialize(result.ptrw(), result.size())) result.clear();
		return result;
	}
	bool load_state(PackedByteArray state) {
		if (!loaded || state.is_empty()) return false;
		audio.clear(); return retro_unserialize(state.ptr(), state.size());
	}
	void reset() { if (loaded) { audio.clear(); retro_reset(); } }
	~GbaCore() { close(); }
};

GbaCore *GbaCore::active = nullptr;

static void initialize(ModuleInitializationLevel level) {
	if (level == MODULE_INITIALIZATION_LEVEL_SCENE) ClassDB::register_class<GbaCore>();
}
static void terminate(ModuleInitializationLevel) {}

extern "C" {
GDExtensionBool GDE_EXPORT swordcraft_library_init(GDExtensionInterfaceGetProcAddress address,
		GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(address, library, initialization);
	init.register_initializer(initialize);
	init.register_terminator(terminate);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
}
