/// @function voice_registry_table()
/// @description Single authoritative static table of known voices: channel, role, selectability,
///              scorability, and embellishment family. Channels are fixed; no dynamic negotiation.
/// @returns {array}  Array of voice registry entry structs
/// @reads   none
/// @writes  none
/// @objects none
/// @callers voice_registry_entry_for_voice, voice_registry_entry_for_channel
function voice_registry_table() {
	static _table = [
		{ voice: "pipes_melody",   channel: 2, role: "melody",  selectable: true, scorable: true, embellishment_family: "pipes" },
		{ voice: "pipes_harmony1", channel: 3, role: "harmony", selectable: true, scorable: true, embellishment_family: "pipes" },
		{ voice: "pipes_harmony2", channel: 4, role: "harmony", selectable: true, scorable: true, embellishment_family: "pipes" },
		{ voice: "pipes_harmony3", channel: 5, role: "harmony", selectable: true, scorable: true, embellishment_family: "pipes" }
	];
	return _table;
}

/// @function voice_registry_canonicalize_voice_name(_voice_name)
/// @description Map legacy/deprecated voice aliases onto their canonical registry name.
/// @param {string} _voice_name  Raw voice name (e.g. "pipes", "harmony1", "pipes_harmony1")
/// @returns {string}  Canonical lowercase voice name
function voice_registry_canonicalize_voice_name(_voice_name) {
	var _name = string_lower(string(_voice_name ?? ""));
	switch (_name) {
		// DEPRECATED — remove after re-exporting all tunes
		case "pipes":    return "pipes_melody";
		case "harmony1": return "pipes_harmony1";
		case "harmony2": return "pipes_harmony2";
		case "harmony3": return "pipes_harmony3";
	}
	return _name;
}

/// @function voice_registry_entry_for_voice(_voice_name)
/// @description Look up a registry entry by voice name, resolving deprecated aliases first.
/// @param {string} _voice_name  Voice name string
/// @returns {struct|undefined}  Registry entry, or undefined if unknown
/// @callers run_build_voice_channel, scr_tune_picker_voice_to_part_channel
function voice_registry_entry_for_voice(_voice_name) {
	var _name = voice_registry_canonicalize_voice_name(_voice_name);
	var _table = voice_registry_table();
	for (var _i = 0; _i < array_length(_table); _i++) {
		if (_table[_i].voice == _name) return _table[_i];
	}
	return undefined;
}

/// @function voice_registry_entry_for_channel(_channel)
/// @description Look up a registry entry by MIDI channel number.
/// @param {real} _channel  MIDI channel number
/// @returns {struct|undefined}  Registry entry, or undefined if unknown
/// @callers gv_is_bagpipe_tune_channel
function voice_registry_entry_for_channel(_channel) {
	var _ch = floor(real(_channel));
	var _table = voice_registry_table();
	for (var _i = 0; _i < array_length(_table); _i++) {
		if (_table[_i].channel == _ch) return _table[_i];
	}
	return undefined;
}
