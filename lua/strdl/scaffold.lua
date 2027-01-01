--- Editor-side song-structure scaffold generation and insertion.
--
-- Owns the bounded template behind `:StrdlScaffold` / `<leader>sC` and the
-- interactive setup behind `:StrdlScaffoldWizard` / `<leader>sW`. `M.generate`
-- turns explicit, bounded options (root, mode, tempo, meter, motif style,
-- instrument presets, per-section instruments, optional drums/bass/synth layers
-- and a built-in studio mixer) into plain Strudel source with mini-notation
-- motifs decoupled from voice bindings; `M.configure` prompts for those options
-- with `vim.ui`. Edits are explicit, bounded and undoable in one step, and
-- never evaluate, grant consent or start a runtime. Choices are ephemeral per
-- insert: no config is changed.
---@module 'strdl.scaffold'

local M = {}

local notify = require('strdl.notify')
local gm_voices = require('strdl.gm_voices')

--- Section names in declaration and timeline order.
---@type string[]
local SECTIONS = { 'intro', 'verse', 'chorus', 'outro' }
local MAX_SECTIONS = 8

--- Default cycle counts paired with `SECTIONS`.
---@type integer[]
local CYCLES = { 4, 8, 8, 4 }

--- Allowed pitch roots (sharp spellings).
---@type string[]
local ROOTS = { 'c', 'c#', 'd', 'd#', 'e', 'f', 'f#', 'g', 'g#', 'a', 'a#', 'b' }

--- Allowed scale modes; names are valid in the pinned `@strudel/web` bundle.
---@type string[]
local MODES = {
  'major', 'minor', 'dorian', 'phrygian', 'lydian', 'mixolydian', 'aeolian',
  'locrian', 'major:pentatonic', 'minor:pentatonic',
}

--- Allowed section lead instruments (superdough synths in the pinned bundle).
---@type string[]
local INSTRUMENTS = { 'sine', 'triangle', 'sawtooth', 'square' }

--- Soundfont voices used by bundled style presets (offline in the pinned bundle).
---@type string[]
local STYLE_VOICES = {
  'gm_tenor_sax', 'gm_trumpet', 'gm_acoustic_bass', 'gm_electric_piano_1',
}

--- Swing suffix applied by bundled styles such as jazz.
---@type string
local SWING_SUFFIX = '.swing(4)'

--- Accepted generated bass voices, including the registered GM synth bass.
---@type string[]
local BASS_VOICES = {
  'sine', 'triangle', 'gm_acoustic_bass', 'gm_synth_bass_1',
}

--- All accepted voice literals for generated and hand-edited scaffolds.
---
--- Derived from the offline built-in synths and the generated GM voice
--- catalogue so `scaffold.validate` and `M.instrument_presets` share one
--- authoritative voice allow-list.
---@type table<string,boolean>
local VOICE_NAMES = {}
for _, name in ipairs(INSTRUMENTS) do VOICE_NAMES[name] = true end
for _, name in ipairs(BASS_VOICES) do VOICE_NAMES[name] = true end
for _, name in ipairs(gm_voices.names()) do VOICE_NAMES[name] = true end

--- Default lead instrument for each section.
---@type table<string,string>
local DEFAULT_INSTRUMENTS = {
  intro = 'sine', verse = 'triangle', chorus = 'sawtooth', outro = 'sine',
}

--- Bounded instrument presets offered by the setup wizard.
--- Each preset maps the four section leads and the voiced optional layers to
--- allow-listed superdough synths or registered GM soundfonts.
---@type table<string,table<string,any>>
local INSTRUMENT_PRESETS = {
  classic = {
    instruments = {
      intro = 'sine', verse = 'triangle', chorus = 'sawtooth', outro = 'sine',
    },
    layer_voices = { bass = 'sine', counter = 'triangle', chords = 'sine' },
  },
  warm = {
    instruments = {
      intro = 'triangle', verse = 'sine', chorus = 'triangle', outro = 'sine',
    },
    layer_voices = { bass = 'sine', counter = 'sine', chords = 'triangle' },
  },
  bright = {
    instruments = {
      intro = 'square', verse = 'sawtooth', chorus = 'square',
      outro = 'sawtooth',
    },
    layer_voices = { bass = 'triangle', counter = 'square', chords = 'triangle' },
  },
  brass = {
    instruments = {
      intro = 'gm_tenor_sax', verse = 'gm_trumpet', chorus = 'gm_tenor_sax',
      outro = 'gm_tenor_sax',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_trumpet',
      chords = 'gm_electric_piano_1',
    },
  },
  keys = {
    instruments = {
      intro = 'gm_electric_piano_1', verse = 'gm_electric_piano_1',
      chorus = 'gm_trumpet', outro = 'gm_electric_piano_1',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_tenor_sax',
      chords = 'gm_electric_piano_1',
    },
  },
  -- Wave 1 genre presets: only registered `GM_FONTS` keys + built-in synths.
  -- Voice registers assume C3-E4 leads, C2-D#3 bass and F3-A4 chords; see
  -- docs/GENRE_PRESETS_MANUAL.md for opt-in listening and caveats.
  classical_orchestra = {
    title = 'Classical orchestra',
    tags = { 'orchestral', 'classical', 'symphonic' },
    instruments = {
      intro = 'gm_clarinet', verse = 'gm_cello',
      chorus = 'gm_brass_section', outro = 'gm_string_ensemble_1',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_cello',
      chords = 'gm_string_ensemble_1',
    },
  },
  baroque_chamber = {
    title = 'Baroque chamber',
    tags = { 'baroque', 'chamber', 'continuo', 'counterpoint' },
    instruments = {
      intro = 'gm_harpsichord', verse = 'gm_cello',
      chorus = 'gm_harpsichord', outro = 'gm_bassoon',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_cello',
      chords = 'gm_harpsichord',
    },
  },
  romantic_salon = {
    title = 'Romantic salon',
    tags = { 'romantic', 'chamber', 'art-song' },
    instruments = {
      intro = 'gm_piano', verse = 'gm_violin',
      chorus = 'gm_cello', outro = 'gm_piano',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_cello', chords = 'gm_piano',
    },
  },
  jazz_combo = {
    title = 'Jazz combo',
    tags = { 'jazz', 'bebop', 'small-combo', 'cool-jazz' },
    instruments = {
      intro = 'gm_tenor_sax', verse = 'gm_trumpet',
      chorus = 'gm_tenor_sax', outro = 'gm_clarinet',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_trombone',
      chords = 'gm_electric_piano_1',
    },
  },
  big_band_swing = {
    title = 'Big band swing',
    tags = { 'big-band', 'swing', 'Broadway', 'jump' },
    instruments = {
      intro = 'gm_brass_section', verse = 'gm_trumpet',
      chorus = 'gm_brass_section', outro = 'gm_trombone',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_tenor_sax',
      chords = 'gm_electric_piano_1',
    },
  },
  blues_jump = {
    title = 'Blues jump',
    tags = { 'blues', 'jump-blues', 'R&B', 'shuffle' },
    instruments = {
      intro = 'gm_trombone', verse = 'gm_tenor_sax',
      chorus = 'gm_trumpet', outro = 'gm_trombone',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_electric_guitar_muted',
      chords = 'gm_electric_piano_1',
    },
  },
  funk_soul = {
    title = 'Funk and soul',
    tags = { 'funk', 'soul', 'neo-soul', 'boogie' },
    instruments = {
      intro = 'gm_electric_piano_1', verse = 'gm_electric_guitar_muted',
      chorus = 'gm_brass_section', outro = 'gm_electric_piano_1',
    },
    layer_voices = {
      bass = 'gm_synth_bass_1', counter = 'gm_tenor_sax',
      chords = 'gm_electric_piano_1',
    },
  },
  disco_orchestral = {
    title = 'Disco orchestral',
    tags = { 'disco', 'orchestral-soul', 'Philly-soul' },
    instruments = {
      intro = 'gm_string_ensemble_1', verse = 'gm_electric_piano_1',
      chorus = 'gm_string_ensemble_1', outro = 'gm_piano',
    },
    layer_voices = {
      bass = 'gm_synth_bass_1', counter = 'gm_cello',
      chords = 'gm_string_ensemble_1',
    },
  },
  gospel_organ_trio = {
    title = 'Gospel organ trio',
    tags = { 'gospel', 'soul-jazz', 'organ-trio' },
    instruments = {
      intro = 'gm_electric_piano_1', verse = 'gm_brass_section',
      chorus = 'gm_electric_piano_1', outro = 'gm_piano',
    },
    layer_voices = {
      bass = 'gm_synth_bass_1', counter = 'gm_tenor_sax',
      chords = 'gm_electric_piano_1',
    },
  },
  rock_classic = {
    title = 'Classic rock',
    tags = { 'rock', 'classic-rock', 'pop-rock' },
    instruments = {
      intro = 'gm_piano', verse = 'gm_electric_guitar_muted',
      chorus = 'gm_electric_guitar_muted', outro = 'gm_piano',
    },
    layer_voices = {
      bass = 'gm_synth_bass_1', counter = 'sawtooth',
      chords = 'gm_electric_piano_1',
    },
  },
  folk_celtic = {
    title = 'Folk and Celtic',
    tags = { 'folk', 'Celtic', 'singer-songwriter', 'acoustic' },
    instruments = {
      intro = 'gm_acoustic_guitar_nylon', verse = 'gm_flute',
      chorus = 'gm_string_ensemble_1', outro = 'gm_acoustic_guitar_nylon',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_cello',
      chords = 'gm_acoustic_guitar_nylon',
    },
  },
  bossa_nova = {
    title = 'Bossa nova',
    tags = { 'Latin', 'bossa-nova', 'MPB', 'Latin-jazz' },
    instruments = {
      intro = 'gm_acoustic_guitar_nylon', verse = 'gm_flute',
      chorus = 'gm_tenor_sax', outro = 'gm_acoustic_guitar_nylon',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_electric_piano_1',
      chords = 'gm_electric_piano_1',
    },
  },
  salsa_mambo = {
    title = 'Salsa mambo',
    tags = { 'Latin', 'salsa', 'mambo', 'Latin-big-band' },
    instruments = {
      intro = 'gm_brass_section', verse = 'gm_trumpet',
      chorus = 'gm_trombone', outro = 'gm_tenor_sax',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_piano', chords = 'gm_piano',
    },
  },
  ambient_drone = {
    title = 'Ambient drone',
    tags = { 'ambient', 'new-age', 'drone', 'minimal' },
    instruments = {
      intro = 'sine', verse = 'gm_string_ensemble_1',
      chorus = 'gm_cello', outro = 'sine',
    },
    layer_voices = {
      bass = 'sine', counter = 'triangle',
      chords = 'gm_string_ensemble_1',
    },
  },
  cinematic_epic = {
    title = 'Cinematic epic',
    tags = { 'cinematic', 'film-score', 'trailer', 'dramatic' },
    instruments = {
      intro = 'gm_cello', verse = 'gm_string_ensemble_1',
      chorus = 'gm_brass_section', outro = 'gm_piano',
    },
    layer_voices = {
      bass = 'gm_acoustic_bass', counter = 'gm_cello',
      chords = 'gm_string_ensemble_1',
    },
  },
  synthwave_electro = {
    title = 'Synthwave electro',
    tags = { 'electronic', 'synthwave', 'retrowave', 'synth-pop' },
    instruments = {
      intro = 'square', verse = 'sawtooth',
      chorus = 'square', outro = 'triangle',
    },
    layer_voices = {
      bass = 'gm_synth_bass_1', counter = 'square', chords = 'triangle',
    },
  },
  hiphop_lofi = {
    title = 'Lo-fi hip-hop',
    tags = { 'hip-hop', 'lo-fi', 'boom-bap', 'hip-hop-soul' },
    instruments = {
      intro = 'gm_electric_piano_1', verse = 'gm_electric_piano_1',
      chorus = 'gm_tenor_sax', outro = 'gm_piano',
    },
    layer_voices = {
      bass = 'gm_synth_bass_1', counter = 'triangle',
      chords = 'gm_electric_piano_1',
    },
  },
  reggae_dub = {
    title = 'Reggae dub',
    tags = { 'reggae', 'dub', 'roots', 'one-drop' },
    instruments = {
      intro = 'gm_electric_piano_1', verse = 'gm_electric_guitar_muted',
      chorus = 'gm_tenor_sax', outro = 'gm_electric_piano_1',
    },
    layer_voices = {
      bass = 'gm_synth_bass_1', counter = 'gm_electric_guitar_muted',
      chords = 'gm_electric_piano_1',
    },
  },
}

--- Ordered instrument preset choices; `custom` asks per-section lead voices.
---
--- The five bundled anchors stay first so bundled style flows and existing
--- operator walks are unchanged; Wave 1 genre presets follow before `custom`.
---@type string[]
local INSTRUMENT_PRESET_CHOICES = {
  'classic', 'warm', 'bright', 'brass', 'keys',
  'classical_orchestra', 'baroque_chamber', 'romantic_salon',
  'jazz_combo', 'big_band_swing', 'blues_jump',
  'funk_soul', 'disco_orchestral', 'gospel_organ_trio',
  'rock_classic', 'folk_celtic', 'bossa_nova', 'salsa_mambo',
  'ambient_drone', 'cinematic_epic', 'synthwave_electro',
  'hiphop_lofi', 'reggae_dub',
  'custom',
}

--- Ordered instrument preset choices for bundled starting styles.
---@type string[]
local BUNDLED_PRESET_CHOICES = { 'classic', 'warm', 'bright', 'brass', 'keys' }

--- Bounded number of instrument presets the wizard can start with.
---@type string[]
local INSTRUMENT_COUNT_CHOICES = { '1', '2', '3', '4', '5' }

--- Bounded number of named sections the custom wizard can start with.
---@type string[]
local SECTION_COUNT_CHOICES = { '1', '2', '3', '4', '5', '6', '7', '8' }

--- Ordered motif styles, from beginner to advanced mini-notation.
---@type string[]
local MOTIF_STYLES = { 'simple', 'syncopated', 'polyrhythmic' }

--- Per-section motif arcs; each maps a section to one motif style.
---@type table<string,table<string,string>>
local MOTIF_ARCS = {
  progressive = {
    intro = 'simple', verse = 'syncopated',
    chorus = 'polyrhythmic', outro = 'syncopated',
  },
  climax = {
    intro = 'simple', verse = 'simple',
    chorus = 'polyrhythmic', outro = 'syncopated',
  },
}

--- Arrangement arcs controlling which sections receive optional layers.
---@type string[]
local ARCS = { 'flat', 'build', 'drop', 'breakdown' }

--- Scale-degree mini-notation motifs per style and section.
--- All styles are verified against the pinned hidden engine.
---@type table<string,table<string,string>>
local MOTIF_PRESETS = {
  simple = {
    intro = '<0 2 4 6>', verse = '<0 2 4 2>*2',
    chorus = '<4 6 7 9>', outro = '<4 2 1 0>',
  },
  syncopated = {
    intro = '<0 ~ 2 [4 6] ~>', verse = '<0 2 ~ 4 [2 4]>*2',
    chorus = '<4@2 6 ~ 7 [9 7]>', outro = '<4 ~ 2 [1 0] ~>',
  },
  polyrhythmic = {
    intro = '0(3,8)', verse = '<0 2 4>*<1 2>',
    chorus = '<0 [2,4] 6 7>', outro = '<4 2>(3,8)',
  },
}

--- Density presets mapping to a starting optional-layer set.
---@type table<string,table<string,boolean>>
local DENSITY_LAYERS = {
  sketch = { drums = false, bass = false, synth = false, counter = false },
  duo = { drums = true, bass = false, synth = false, counter = false },
  band = { drums = true, bass = true, synth = true, counter = false },
  ensemble = { drums = true, bass = true, synth = true, counter = true },
}

--- Ordered density choices; `custom` uses the explicit layer prompt.
---@type string[]
local DENSITIES = { 'sketch', 'duo', 'band', 'ensemble', 'custom' }

--- Bounded mixer presets emitted inside a generated scaffold.
---@type string[]
local MIXER_CHOICES = { 'studio', 'off' }

--- Ordered bundled starting styles.
---@type string[]
local STYLES = {
  'custom', 'minimal', 'house', 'techno', 'breakbeat', 'ambient',
  'jazz', 'cinematic',
}

--- Mode families used to select style-specific harmonic formulas.
---@type table<string,string>
local MODE_FAMILY = {
  major = 'major_like', lydian = 'major_like', mixolydian = 'major_like',
  ['major:pentatonic'] = 'major_like',
  minor = 'minor_like', dorian = 'minor_like', phrygian = 'minor_like',
  aeolian = 'minor_like', locrian = 'minor_like',
  ['minor:pentatonic'] = 'minor_like',
}

--- Style-specific chord progressions (semitone offsets and default-dictionary
--- suffixes). Official Strudel voicing dictionary supports m, o, aug, m7, 7,
--- ^7, 69, m7b5, 7b9, 7b13, o7, 7#11, 7#9, mM7 and m6.
---@type table<string,table<string,{ [1]: integer, [2]: string }[]>>
local STYLE_PROGRESSIONS = {
  house = {
    minor_like = { { 0, 'm7' }, { 8, '7' }, { 3, '7' }, { 10, '7' } },
    major_like = { { 0, '^7' }, { 9, 'm7' }, { 5, '^7' }, { 7, '7' } },
  },
  techno = {
    minor_like = { { 0, 'm' }, { 0, 'm' }, { 8, '' }, { 0, 'm' } },
    major_like = { { 0, '' }, { 0, '' }, { 5, '' }, { 0, '' } },
  },
  breakbeat = {
    minor_like = { { 0, 'm7' }, { 8, '' }, { 3, '7' }, { 10, 'm7' } },
    major_like = { { 0, '^7' }, { 9, 'm7' }, { 5, '7' }, { 7, 'm7' } },
  },
  ambient = {
    major_like = { { 0, '^7' }, { 7, '^7' }, { 9, 'm7' }, { 5, '^7' } },
    minor_like = { { 0, 'mM7' }, { 8, '^7' }, { 3, '^7' }, { 10, 'm7' } },
  },
  jazz = {
    major_like = { { 2, 'm7' }, { 7, '7' }, { 0, '^7' }, { 9, 'm7' } },
    minor_like = { { 0, 'm7' }, { 5, '7' }, { 10, '^7' }, { 3, 'm7' } },
  },
  cinematic = {
    minor_like = { { 0, 'm' }, { 8, '' }, { 3, '' }, { 10, '' } },
    major_like = { { 0, '' }, { 10, '' }, { 8, '' }, { 10, '' } },
  },
}

--- Bundled starting styles; all patterns are verified in the pinned engine.
---@type table<string,table<string,any>>
local STYLE_PRESETS = {
  minimal = {
    motifs = 'simple', arc = 'flat', bpm = 96, beats_per_cycle = 4,
    density = 'sketch',
    layer_patterns = {
      drums = '<bd ~ ~ ~>', bass = '<0 ~ 4 ~>', synth = '<0 4 7>',
      counter = '<7 ~ 6 ~>',
    },
  },
  house = {
    motifs = 'syncopated', arc = 'build', bpm = 124, beats_per_cycle = 4,
    layers = { drums = true, bass = true, synth = true, counter = true,
      chords = true },
    layer_patterns = {
      -- Classic four-on-the-floor with offbeat hat/clap (strudel.cc guide).
      drums = 'bd*4, [- cp]*2, [- hh]*4',
      bass = '[- 0 - 4]*2', synth = '<0 4 7>', counter = '<7 6 4 2>',
    },
  },
  techno = {
    motifs = 'polyrhythmic', arc = 'drop', bpm = 132, beats_per_cycle = 4,
    layers = { drums = true, bass = true, synth = true, counter = true,
      chords = true },
    layer_patterns = {
      drums = 'bd*4, [~ hh]*4, cp(3,8)', bass = '0(3,8)',
      synth = '<0 7>', counter = '<7 ~ 7 6>',
    },
  },
  breakbeat = {
    motifs = 'polyrhythmic', arc = 'build', bpm = 172,
    beats_per_cycle = 4,
    layers = { drums = true, bass = true, synth = true, counter = true,
      chords = true },
    layer_patterns = {
      -- Syncopated kick/snare break with sixteenth hats at jungle tempo;
      -- uses only the offline default drum map.
      drums = 'bd ~ [~ bd] ~ [~ ~ bd], ~ sn ~ [~ sn] ~, hh*16',
      bass = '<0 ~ 4 2>*2', synth = '<0 4 7>', counter = '<7 6 ~ 4>',
    },
  },
  ambient = {
    motifs = 'syncopated', arc = 'flat', bpm = 72, beats_per_cycle = 4,
    layers = { drums = false, bass = true, synth = true, counter = false,
      chords = true },
    layer_patterns = {
      drums = '<bd ~ sd ~>', bass = '<0 ~ ~ ~>', synth = '<0 4 7>',
      counter = '<7 ~ 6 ~>',
    },
  },
  jazz = {
    motifs = 'syncopated', arc = 'flat', bpm = 116, beats_per_cycle = 4,
    swing = true,
    layers = { drums = true, bass = true, synth = false, counter = true,
      chords = true },
    -- Only built-in superdough synths: GM soundfonts and the ride sample need
    -- network assets and are silent in the offline controlled session.
    instruments = {
      intro = 'triangle', verse = 'triangle',
      chorus = 'sine', outro = 'triangle',
    },
    layer_voices = {
      bass = 'triangle', counter = 'triangle', chords = 'sine',
    },
    layer_patterns = {
      -- Swung hat ride pattern + walking bass over the ii-V-I-vi turnaround.
      drums = 'hh*8, [~ hh]*2, cp*2',
      bass = '<[1 3 5 7] [4 6 1 3] [0 2 4 6] [5 0 2 4]>',
      synth = '<0 4 7>', counter = '<7 6 5 4>',
    },
  },
  cinematic = {
    motifs = 'syncopated', arc = 'build', bpm = 88, beats_per_cycle = 4,
    layers = { drums = true, bass = true, synth = true, counter = true,
      chords = true },
    layer_patterns = {
      drums = 'bd(3,8), sd(3,8)', bass = '<0 ~ 0 ~ 4 ~ 2 ~>',
      synth = '<0 4 7>', counter = '<7 7 6 4>',
    },
  },
}

--- Default mini-notation strings for optional layers.
---@type table<string,string>
local DEFAULT_LAYER_PATTERNS = {
  drums = '<bd ~ sd ~>', bass = '<0 0 4 2>', synth = '<0 4 7>',
  counter = '<7 6 4 2>', chords = '<C Am F G>',
}

--- Four-chord progression intervals (semitones and quality suffix) per mode.
---@type table<string,{ [1]: integer, [2]: string }[]>
local PROGRESSIONS = {
  major = { { 0, '' }, { 9, 'm' }, { 5, '' }, { 7, '' } },
  minor = { { 0, 'm' }, { 8, '' }, { 3, '' }, { 10, '' } },
  dorian = { { 0, 'm' }, { 10, '' }, { 5, '' }, { 7, 'm' } },
  phrygian = { { 0, 'm' }, { 1, '' }, { 3, '' }, { 5, 'm' } },
  lydian = { { 0, '' }, { 2, '' }, { 4, 'm' }, { 7, '' } },
  mixolydian = { { 0, '' }, { 10, '' }, { 5, '' }, { 7, 'm' } },
  aeolian = { { 0, 'm' }, { 8, '' }, { 3, '' }, { 10, '' } },
  locrian = { { 0, 'm' }, { 3, '' }, { 5, 'm' }, { 6, '' } },
  ['major:pentatonic'] = { { 0, '' }, { 9, 'm' }, { 5, '' }, { 7, '' } },
  ['minor:pentatonic'] = { { 0, 'm' }, { 8, '' }, { 3, '' }, { 10, '' } },
}

--- Default chord voice for the harmony layer.
---@type string
local DEFAULT_CHORDS_VOICE = 'sine'

--- Optional section gains preserving the original dynamic shape.
---@type table<string,number>
local SECTION_GAINS = { chorus = 0.6, outro = 0.7 }

--- Resolve the built-in section slot for a one-based section position.
---@param index integer One-based section position.
---@return string Canonical slot name from `SECTIONS`.
---@private
local function section_slot(index)
  return SECTIONS[((index - 1) % #SECTIONS) + 1]
end

--- Resolve the one-based position of one section inside a section list.
---@param sections string[]|nil Active section names; defaults to `SECTIONS`.
---@param section string Section name to locate.
---@return integer|nil One-based position, or nil when absent.
---@private
local function section_position(sections, section)
  for index, name in ipairs(sections or SECTIONS) do
    if name == section then
      return index
    end
  end
  return nil
end

--- Default name for a section position; repeated cycles get an id from 1.
---@param index integer One-based section position.
---@return string Built-in slot name, or slot name plus its repeat id.
---@private
local function default_section_name(index)
  local slot = section_slot(index)
  if index <= #SECTIONS then
    return slot
  end
  return slot .. tostring(math.floor((index - 1) / #SECTIONS))
end

--- Resolve the wizard's ordered section names, including empty-input defaults.
---@param answers table Collected answers.
---@return string[] Active section names in order.
---@private
local function answer_sections(answers)
  local count = tonumber(answers.section_count) or #SECTIONS
  local out = {}
  for index = 1, count do
    local name = answers['section_name_' .. index]
    out[index] = (type(name) == 'string' and name ~= '')
      and name or default_section_name(index)
  end
  return out
end

--- Ordered optional layer names.
---@type string[]
local LAYER_NAMES = { 'drums', 'bass', 'synth', 'counter', 'chords' }

--- Check that a user-supplied section name is a safe unique identifier.
---@param name string Candidate section name.
---@return boolean True when the name is bounded and not reserved.
---@private
local function valid_section_name(name)
  return type(name) == 'string' and #name >= 1 and #name <= 24
    and name:match('^[A-Za-z_][A-Za-z0-9_]*$') ~= nil
    and not vim.tbl_contains(LAYER_NAMES, name)
    and not vim.tbl_contains({ 'SCALE', 'BPM', 'BEATS' }, name)
end

--- Build the canonical lead expression for one section.
---@param section string Section name.
---@param sections string[]|nil Active section names for positional gain lookup.
---@return string Lead expression binding that section's motif and voice.
---@private
local function section_lead(section, sections)
  local lead = 'n(' .. section .. 'Notes).scale(SCALE).sound('
    .. section .. 'Voice)'
  local index = section_position(sections, section)
  local slot = index and section_slot(index) or section
  local gain = SECTION_GAINS[slot]
  if gain then
    lead = lead .. '.gain(' .. gain .. ')'
  end
  return lead
end

--- All optional layers are off by default.
---@type table<string,boolean>
local DEFAULT_LAYERS = {
  drums = false, bass = false, synth = false, counter = false,
  chords = false,
}

--- Prompt choices for beats per cycle (4 = common 4/4 time).
---@type string[]
local BEATS_CHOICES = { '3', '4', '5', '6', '8' }

--- Prompt choices for optional layers and their parsed layer sets.
---@type string[]
local LAYER_CHOICES = {
  'off', 'drums', 'bass', 'synth', 'counter', 'drums + bass',
  'drums + synth', 'bass + synth', 'drums + counter', 'bass + counter',
  'synth + counter', 'all',
}

--- Parsed layer sets keyed by `LAYER_CHOICES` label.
---@type table<string,table<string,boolean>>
local LAYER_MAP = {
  off = { drums = false, bass = false, synth = false, counter = false },
  drums = { drums = true, bass = false, synth = false, counter = false },
  bass = { drums = false, bass = true, synth = false, counter = false },
  synth = { drums = false, bass = false, synth = true, counter = false },
  counter = { drums = false, bass = false, synth = false, counter = true },
  ['drums + bass'] = { drums = true, bass = true, synth = false, counter = false },
  ['drums + synth'] = { drums = true, bass = false, synth = true, counter = false },
  ['bass + synth'] = { drums = false, bass = true, synth = true, counter = false },
  ['drums + counter'] = { drums = true, bass = false, synth = false, counter = true },
  ['bass + counter'] = { drums = false, bass = true, synth = false, counter = true },
  ['synth + counter'] = { drums = false, bass = false, synth = true, counter = true },
  all = { drums = true, bass = true, synth = true, counter = true,
    chords = true },
}

--- Prompt choices for the dedicated harmony toggle.
---@type string[]
local HARMONY_CHOICES = { 'off', 'chords' }

--- Group headings emitted between declaration blocks.
---@type string[]
local GROUP_HEADINGS = {
  '// --- motifs (mini-notation only) ---',
  '// --- voices (instrument + mix) ---',
  '// --- optional layers ---',
  '// --- sections ---',
}

--- Instrument separator comments emitted before each optional layer group.
---@type table<string,string>
local LAYER_COMMENTS = {
  drums = '// drums',
  bass = '// bass',
  synth = '// synth',
  counter = '// counter',
  chords = '// chords',
}

--- Optional verified mini-notation transformation hint line.
---@type string
local HINT_LINE = '// try: .slow(2)  @0.5  ?0.6  !3  (3,8)  *<1 2>'
  .. '  .every(2, x => x.slow(2))'

--- Maximum accepted template size in bytes.
---@type integer
local MAX_BYTES = 32768

--- Maximum accepted template line count.
---@type integer
local MAX_LINES = 256

--- Minimum and maximum accepted tempo in BPM.
---@type integer
local MIN_BPM = 40
local MAX_BPM = 240

--- Minimum and maximum accepted beats per cycle.
---@type integer
local MIN_BEATS = 1
local MAX_BEATS = 8

--- Maximum cycle count for one arrange section.
---@type integer
local MAX_CYCLES = 64

--- Allowed characters inside a mini-notation string literal.
---@type string
local MINI_PATTERN = '^[%w%s%.%(%)%[%]%<%>%*%/%+%-%:%~%,%#%@%?!|%^]+$'

--- Build an `{ code, message }` error for a refused scaffold edit.
---@param code string Stable error code.
---@param message string Human-readable reason.
---@return table Error carrying `code` and `message`.
---@private
local function fail(code, message)
  return { code = code, message = message }
end

--- Report a refusal or outcome non-modally without ever raising.
---@param message string Text to show.
---@param level string|nil Optional log level name: `'warn'` or `'info'`.
---@return nil Nothing; the function notifies.
---@private
local function report(message, level)
  local level_id = level == 'warn' and vim.log.levels.WARN or vim.log.levels.INFO
  notify.safe('strdl.nvim scaffold: ' .. message, level_id, { title = 'strdl.nvim' })
end

--- Build the four-chord progression for one root, mode and style.
---
--- Chord symbols are absolute note names, so they must be rewritten when the
--- key changes unless the operator has hand-edited them. Each bundled style
--- selects a style-specific harmonic formula by mode family; custom and
--- minimal use the diatonic mode table.
---@param root string Pitch root from `ROOTS`.
---@param mode string Scale mode from `MODES`.
---@param style string|nil Bundled style from `STYLES`.
---@return string|nil Mini-notation chord pattern such as `<Dm Bb F C>`.
function M.chord_progression(root, mode, style)
  local root_index = 0
  for index, candidate in ipairs(ROOTS) do
    if candidate == root then
      root_index = index
      break
    end
  end
  local style_progression = style and STYLE_PROGRESSIONS[style]
  local family = MODE_FAMILY[mode]
  local degrees = (style_progression and family and style_progression[family])
    or PROGRESSIONS[mode]
  if root_index == 0 or not degrees then
    return nil
  end
  local symbols = {}
  for _, degree in ipairs(degrees) do
    local name = ROOTS[((root_index - 1 + degree[1]) % 12) + 1]:upper()
    symbols[#symbols + 1] = name .. degree[2]
  end
  return '<' .. table.concat(symbols, ' ') .. '>'
end

--- Return a fresh copy of the default generator options.
---@return table Options with default root, mode, tempo, meter, motifs and layers.
function M.defaults()
  local instruments = {}
  local layers = {}
  local cycles = {}
  for index, name in ipairs(SECTIONS) do
    instruments[name] = DEFAULT_INSTRUMENTS[name]
    cycles[index] = CYCLES[index]
  end
  local layer_patterns = {}
  for _, name in ipairs(LAYER_NAMES) do
    layers[name] = DEFAULT_LAYERS[name]
    layer_patterns[name] = DEFAULT_LAYER_PATTERNS[name]
  end
  return {
    root = 'c', mode = 'major', bpm = 120, beats_per_cycle = 4,
    motifs = 'simple', motif_arc = 'flat', arc = 'flat',
    style = 'custom', density = 'custom', hints = false, swing = false,
    cycles = cycles, instruments = instruments, layers = layers,
    layer_patterns = layer_patterns, layer_voices = {}, mixer = 'studio',
    sections = { unpack(SECTIONS) },
  }
end

--- Derive the on-demand network requirement for one instrument preset.
---
--- A preset is network-dependent when any of its section leads or layer voices
--- resolves through the generated GM voice catalogue. Offline built-in synths
--- return false; unknown preset names return nil.
---@param name string Instrument preset id.
---@return boolean|nil True when a GM voice is used, false for offline-only,
---   or nil when the preset is unknown.
function M.preset_network_required(name)
  local preset = type(name) == 'string' and INSTRUMENT_PRESETS[name] or nil
  if not preset then
    return nil
  end
  for _, voice in pairs(preset.instruments) do
    if gm_voices.network_required(voice) then
      return true
    end
  end
  for _, voice in pairs(preset.layer_voices) do
    if gm_voices.network_required(voice) then
      return true
    end
  end
  return false
end

--- Expose the bounded instrument preset catalogue with derived metadata.
---
--- Returns copies so callers cannot mutate the generator tables. Every entry
--- carries `id`, `title`, `tags`, `network_required`, `instruments` and
--- `layer_voices`; the five bundled anchors appear first.
---@return table[] Ordered instrument preset metadata records.
function M.instrument_presets()
  local out = {}
  for _, id in ipairs(INSTRUMENT_PRESET_CHOICES) do
    local preset = INSTRUMENT_PRESETS[id]
    if preset then
      out[#out + 1] = {
        id = id,
        title = preset.title or id,
        tags = { unpack(preset.tags or {}) },
        network_required = M.preset_network_required(id),
        instruments = vim.deepcopy(preset.instruments),
        layer_voices = vim.deepcopy(preset.layer_voices),
      }
    end
  end
  return out
end

--- Expose bounded option vocabularies for UI and tests.
---@return table Tables of allowed values and bounds.
function M.options()
  return {
    roots = { unpack(ROOTS) },
    modes = { unpack(MODES) },
    instruments = { unpack(INSTRUMENTS) },
    instrument_presets = { unpack(INSTRUMENT_PRESET_CHOICES) },
    motif_styles = { unpack(MOTIF_STYLES) },
    motif_arcs = { 'flat', 'progressive', 'climax' },
    arcs = { unpack(ARCS) },
    densities = { unpack(DENSITIES) },
    styles = { unpack(STYLES) },
    layers = { unpack(LAYER_NAMES) },
    layer_choices = { unpack(LAYER_CHOICES) },
    mixers = { unpack(MIXER_CHOICES) },
    beats_choices = { unpack(BEATS_CHOICES) },
    sections = { unpack(SECTIONS) }, max_sections = MAX_SECTIONS,
    min_bpm = MIN_BPM, max_bpm = MAX_BPM,
    min_beats = MIN_BEATS, max_beats = MAX_BEATS,
    min_cycles = 1, max_cycles = MAX_CYCLES,
  }
end

--- Return a fresh copy of the optional-layer set for one density preset.
---@param density string Density id from `DENSITIES`.
---@return table<string,boolean>|nil Layer mask, or nil for an unknown density.
function M.layers_for_density(density)
  local preset = DENSITY_LAYERS[density]
  if not preset then
    return nil
  end
  local layers = {}
  for name, enabled in pairs(preset) do
    layers[name] = enabled
  end
  return layers
end

--- Copy a bounded voice map so presets never share mutable tables.
---@param map table<string,string>|nil Section or layer voice map.
---@return table<string,string> Fresh copy of the map.
---@private
local function copy_voice_map(map)
  local out = {}
  for name, voice in pairs(map or {}) do
    out[name] = voice
  end
  return out
end

--- Assign chosen presets to successive sections and merge their layer voices.
---
--- Preset `i` supplies the lead voice for section `i`, cycling when fewer
--- presets are chosen than sections; layer voices merge in order so later
--- presets override earlier ones. Empty input yields empty voice maps.
---@param chosen string[] Ordered allow-listed preset names.
---@param sections string[] Active section names in order.
---@return table<string,string> Lead voice per section.
---@return table<string,string> Merged layer voices.
---@private
local function voices_for_presets(chosen, sections)
  local instruments, layer_voices = {}, {}
  local count = #chosen
  if count == 0 then
    return instruments, layer_voices
  end
  for index = 1, #sections do
    local section = sections[index]
    local preset = INSTRUMENT_PRESETS[chosen[((index - 1) % count) + 1]]
    if preset then
      instruments[section] = preset.instruments[section_slot(index)]
    end
  end
  for _, name in ipairs(chosen) do
    local preset = INSTRUMENT_PRESETS[name]
    if preset then
      for layer, voice in pairs(preset.layer_voices) do
        layer_voices[layer] = voice
      end
    end
  end
  return instruments, layer_voices
end

--- Validate and normalize generator options without mutating the input.
---@param opts table|nil Generator options; `nil` uses `M.defaults()`.
---@return table|nil Normalized options, or nil on an invalid option.
---@return table|nil `invalid_options` error with a reason.
function M.normalize_opts(opts)
  local defaults = M.defaults()
  if opts == nil then
    return defaults, nil
  end
  if type(opts) ~= 'table' then
    return nil, fail('invalid_options', 'scaffold options must be a table')
  end
  local allowed = {
    root = true, mode = true, bpm = true, beats_per_cycle = true,
    motifs = true, motif_arc = true, arc = true, style = true, density = true,
    cycles = true, instruments = true, layers = true, layer_patterns = true,
    layer_voices = true, hints = true, swing = true, mixer = true,
    sections = true,
  }
  for key in pairs(opts) do
    if not allowed[key] then
      return nil, fail('invalid_options', 'unknown scaffold option: ' .. tostring(key))
    end
  end
  local result = defaults
  if opts.sections ~= nil then
    if type(opts.sections) ~= 'table' or #opts.sections < 1
        or #opts.sections > MAX_SECTIONS then
      return nil, fail('invalid_options',
        'sections must have 1 to ' .. MAX_SECTIONS .. ' names')
    end
    local seen = {}
    for _, name in ipairs(opts.sections) do
      if not valid_section_name(name) or seen[name] then
        return nil, fail('invalid_options', 'invalid or duplicate section name')
      end
      seen[name] = true
    end
    result.sections = {}
    for index, name in ipairs(opts.sections) do
      result.sections[index] = name
    end
    result.cycles = {}
    result.instruments = {}
    for index, name in ipairs(result.sections) do
      local slot = section_slot(index)
      result.cycles[index] = CYCLES[((index - 1) % #CYCLES) + 1]
      result.instruments[name] = DEFAULT_INSTRUMENTS[slot]
    end
  end
  result.style = opts.style == nil and defaults.style or opts.style
  if not vim.tbl_contains(STYLES, result.style) then
    return nil, fail('invalid_options', 'unsupported starting style')
  end
  local preset = result.style ~= 'custom' and STYLE_PRESETS[result.style] or nil
  if preset then
    result.motifs = preset.motifs
    result.arc = preset.arc
    result.bpm = preset.bpm
    result.beats_per_cycle = preset.beats_per_cycle
    result.density = preset.density or 'custom'
    if preset.layers then
      for name, enabled in pairs(preset.layers) do
        result.layers[name] = enabled
      end
    end
    if preset.layer_patterns then
      for name, pattern in pairs(preset.layer_patterns) do
        result.layer_patterns[name] = pattern
      end
    end
    if preset.instruments then
      for name, instrument in pairs(preset.instruments) do
        local index = section_position(SECTIONS, name)
        local target = index and result.sections[index] or name
        if vim.tbl_contains(result.sections, target) then
          result.instruments[target] = instrument
        end
      end
    end
    if preset.layer_voices then
      for name, voice in pairs(preset.layer_voices) do
        result.layer_voices[name] = voice
      end
    end
    if preset.swing then
      result.swing = true
    end
  end
  if opts.hints ~= nil and type(opts.hints) ~= 'boolean' then
    return nil, fail('invalid_options', 'hints must be a boolean')
  end
  if opts.swing ~= nil and type(opts.swing) ~= 'boolean' then
    return nil, fail('invalid_options', 'swing must be a boolean')
  end
  result.hints = opts.hints == nil and defaults.hints or opts.hints
  result.swing = opts.swing == nil and result.swing or opts.swing
  result.mixer = opts.mixer == nil and defaults.mixer or opts.mixer
  if not vim.tbl_contains(MIXER_CHOICES, result.mixer) then
    return nil, fail('invalid_options', 'unsupported scaffold mixer preset')
  end
  result.root = opts.root == nil and defaults.root or opts.root
  result.mode = opts.mode == nil and defaults.mode or opts.mode
  result.motifs = opts.motifs == nil and result.motifs or opts.motifs
  result.motif_arc = opts.motif_arc == nil and result.motif_arc or opts.motif_arc
  result.arc = opts.arc == nil and result.arc or opts.arc
  if not vim.tbl_contains(ROOTS, result.root) then
    return nil, fail('invalid_options', 'unsupported root note')
  end
  if not vim.tbl_contains(MODES, result.mode) then
    return nil, fail('invalid_options', 'unsupported scale mode')
  end
  if type(result.motifs) == 'table' then
    for section, style in pairs(result.motifs) do
      if not (vim.tbl_contains(result.sections, section)
          or vim.tbl_contains(SECTIONS, section))
          or not vim.tbl_contains(MOTIF_STYLES, style) then
        return nil, fail('invalid_options', 'unsupported section motif style')
      end
    end
  elseif not vim.tbl_contains(MOTIF_STYLES, result.motifs) then
    return nil, fail('invalid_options', 'unsupported motif style')
  end
  if not ({ flat = true, progressive = true, climax = true })[result.motif_arc] then
    return nil, fail('invalid_options', 'unsupported motif arc')
  end
  if not vim.tbl_contains(ARCS, result.arc) then
    return nil, fail('invalid_options', 'unsupported arrangement arc')
  end
  result.bpm = opts.bpm == nil and defaults.bpm or opts.bpm
  if type(result.bpm) ~= 'number' or result.bpm % 1 ~= 0
      or result.bpm < MIN_BPM or result.bpm > MAX_BPM then
    return nil, fail('invalid_options', 'BPM must be an integer from 40 to 240')
  end
  result.beats_per_cycle = opts.beats_per_cycle == nil
    and defaults.beats_per_cycle or opts.beats_per_cycle
  if type(result.beats_per_cycle) ~= 'number' or result.beats_per_cycle % 1 ~= 0
      or result.beats_per_cycle < MIN_BEATS or result.beats_per_cycle > MAX_BEATS then
    return nil, fail('invalid_options', 'beats per cycle must be an integer from 1 to 8')
  end
  if opts.cycles ~= nil then
    if type(opts.cycles) ~= 'table' or #opts.cycles ~= #result.sections then
      return nil, fail('invalid_options',
        'section cycles must have ' .. #result.sections .. ' values')
    end
    for index, count in ipairs(opts.cycles) do
      if type(count) ~= 'number' or count % 1 ~= 0
          or count < 1 or count > MAX_CYCLES then
        return nil, fail('invalid_options', 'section cycles must be integers from 1 to 64')
      end
      result.cycles[index] = count
    end
  end
  if opts.instruments ~= nil then
    if type(opts.instruments) ~= 'table' then
      return nil, fail('invalid_options', 'instruments must be a table')
    end
    for section, instrument in pairs(opts.instruments) do
      local index = section_position(SECTIONS, section)
      local target = index and result.sections[index] or section
      if not vim.tbl_contains(result.sections, target)
          or not VOICE_NAMES[instrument] then
        return nil, fail('invalid_options', 'unsupported section instrument')
      end
      result.instruments[target] = instrument
    end
  end
  if opts.layer_voices ~= nil then
    if type(opts.layer_voices) ~= 'table' then
      return nil, fail('invalid_options', 'layer_voices must be a table')
    end
    for name, voice in pairs(opts.layer_voices) do
      if not vim.tbl_contains(LAYER_NAMES, name) or not VOICE_NAMES[voice] then
        return nil, fail('invalid_options', 'unsupported layer voice')
      end
      result.layer_voices[name] = voice
    end
  end
  result.density = opts.density == nil and result.density or opts.density
  if not vim.tbl_contains(DENSITIES, result.density) then
    return nil, fail('invalid_options', 'unsupported density preset')
  end
  if opts.layers ~= nil then
    if type(opts.layers) ~= 'table' then
      return nil, fail('invalid_options', 'layers must be a table')
    end
    for name, enabled in pairs(opts.layers) do
      if not vim.tbl_contains(LAYER_NAMES, name) or type(enabled) ~= 'boolean' then
        return nil, fail('invalid_options', 'unsupported optional layer')
      end
      result.layers[name] = enabled
    end
  elseif result.density ~= 'custom' then
    for name, enabled in pairs(DENSITY_LAYERS[result.density]) do
      result.layers[name] = enabled
    end
  end
  if opts.layer_patterns ~= nil then
    if type(opts.layer_patterns) ~= 'table' then
      return nil, fail('invalid_options', 'layer_patterns must be a table')
    end
    for name, pattern in pairs(opts.layer_patterns) do
      if not vim.tbl_contains(LAYER_NAMES, name) then
        return nil, fail('invalid_options', 'unsupported layer pattern name')
      end
      result.layer_patterns[name] = pattern
    end
  end
  if not opts.layer_patterns or opts.layer_patterns.chords == nil then
    local progression = M.chord_progression(result.root, result.mode, result.style)
    if progression then
      result.layer_patterns.chords = progression
    end
  end
  for name, pattern in pairs(result.layer_patterns) do
    if type(pattern) ~= 'string' or pattern == '' or #pattern > 128
        or pattern:find('"') or pattern:match(MINI_PATTERN) == nil then
      return nil, fail('invalid_options', 'unsupported layer pattern for ' .. name)
    end
  end
  return result, nil
end

--- Build the default scaffold as buffer lines.
---
--- Kept as the canonical fast-insert template; `M.generate(M.defaults())`
--- produces the same lines.
---@return string[] Template lines in insertion order.
function M.lines()
  local lines, err = M.generate(M.defaults())
  if not lines then
    error(err and err.message or 'scaffold generation failed')
  end
  return lines
end

--- Decide whether one arrangement arc includes a layer in a section.
---@param arc string Arrangement arc id.
---@param index integer One-based section position.
---@param name string Layer name.
---@return boolean True when the layer enters in that section.
---@private
local function arc_allows(arc, index, name)
  if arc == 'flat' then
    return true
  end
  local slot = section_slot(index)
  if arc == 'build' then
    if slot == 'intro' then return false end
    if slot == 'verse' then return name == 'bass' end
    if slot == 'outro' then return name == 'synth' end
    return true
  end
  if arc == 'drop' then
    return slot ~= 'outro' or name == 'synth'
  end
  -- breakdown: drums-only verse, stripped outro
  if slot == 'verse' then return name == 'drums' end
  if slot == 'outro' then return false end
  return true
end

--- Generate bounded Strudel source for one four-section project.
---
--- Output carries `@strdl` metadata, `SCALE`/`BPM`/`BEATS` constants and
--- `setcpm(BPM/BEATS)`, four mini-notation motif strings decoupled from
--- per-section voice bindings, optional `drums`/`bass`/`synth` layer patterns
--- and bindings, named section expressions, a marker-delimited `studio` mixer
--- over the section tracks and one `arrange` timeline routed through those mix
--- strips. `mixer = 'off'` omits the block. It never evaluates or touches a
--- runtime.
---@param opts table|nil Bounded generator options (see `M.normalize_opts`).
---@return string[]|nil Generated lines, or nil on invalid options.
---@return table|nil `invalid_options` error with a reason.
function M.generate(opts)
  local cfg, err = M.normalize_opts(opts)
  if not cfg then
    return nil, err
  end
  local mode_label = cfg.mode:gsub(':', ' ')
  local mode_tag = cfg.mode:gsub(':', '-')
  local scale = cfg.root .. ':' .. cfg.mode
  local motif_map = type(cfg.motifs) == 'table' and cfg.motifs
    or MOTIF_ARCS[cfg.motif_arc] or {}
  local lines = {
    '// @strdl title: ' .. cfg.root:upper() .. ' ' .. mode_label .. ' sketch',
    '// @strdl tags: scaffold, ' .. cfg.root .. '-' .. mode_tag .. ', '
      .. cfg.bpm .. 'bpm'
      .. (cfg.style ~= 'custom' and ', ' .. cfg.style or ''),
    '// @strdl description: '
      .. (#cfg.sections == 4 and 'Four' or tostring(#cfg.sections))
      .. '-section live-coding starting point.',
    'const SCALE = "' .. scale .. '"',
    'const BPM = ' .. cfg.bpm,
    'const BEATS = ' .. cfg.beats_per_cycle,
    'setcpm(BPM/BEATS)',
    '',
    GROUP_HEADINGS[1],
  }
  if cfg.hints then
    lines[#lines + 1] = HINT_LINE
  end
  for index, section in ipairs(cfg.sections) do
    local slot = section_slot(index)
    local style = motif_map[section] or motif_map[slot]
      or (type(cfg.motifs) == 'string' and cfg.motifs or 'simple')
    lines[#lines + 1] = 'const ' .. section .. 'Notes = "'
      .. MOTIF_PRESETS[style][slot] .. '"'
  end
  lines[#lines + 1] = ''
  lines[#lines + 1] = GROUP_HEADINGS[2]
  for _, section in ipairs(cfg.sections) do
    lines[#lines + 1] = 'const ' .. section .. 'Voice = "' .. cfg.instruments[section] .. '"'
  end
  local masks = {}
  local used = {}
  for index, _section in ipairs(cfg.sections) do
    masks[index] = {}
    for _, name in ipairs(LAYER_NAMES) do
      if cfg.layers[name] and arc_allows(cfg.arc, index, name) then
        masks[index][name] = true
        used[name] = true
      end
    end
  end
  local has_layers = used.drums or used.bass or used.synth or used.counter
    or used.chords
  -- Applying .swing(4) to every layer duplicates haps on each binding and
  -- expands chord(...).voicing() ninefold, causing audible lag. Swing the
  -- drum ride pattern only; bass, comping and leads stay at natural density.
  local swing = ''
  local drums_swing = cfg.swing and SWING_SUFFIX or ''
  local layer_voices = cfg.layer_voices or {}
  if has_layers then
    lines[#lines + 1] = ''
    lines[#lines + 1] = GROUP_HEADINGS[3]
    --- Append one labelled instrument group to the generated lines.
    ---@param name string Key in `LAYER_COMMENTS`.
    ---@param defs string[] Declarations belonging to that instrument.
    ---@private
    local function add_layer(name, defs)
      lines[#lines + 1] = ''
      lines[#lines + 1] = LAYER_COMMENTS[name]
      for _, line in ipairs(defs) do
        lines[#lines + 1] = line
      end
    end
    if used.drums then
      add_layer('drums', {
        'const drumsNotes = "' .. cfg.layer_patterns.drums .. '"',
        'const drums = s(drumsNotes)' .. drums_swing,
      })
    end
    if used.bass then
      add_layer('bass', {
        'const bassNotes = "' .. cfg.layer_patterns.bass .. '"',
        'const bass = n(bassNotes).scale(SCALE).transpose(-12)'
          .. '.sound("' .. (layer_voices.bass or 'sine') .. '").gain(0.8)'
          .. swing,
      })
    end
    if used.synth then
      add_layer('synth', {
        'const synthNotes = "' .. cfg.layer_patterns.synth .. '"',
        'const synth = n(synthNotes).scale(SCALE)'
          .. '.sound("sawtooth").gain(0.25).slow(2)' .. swing,
      })
    end
    if used.counter then
      add_layer('counter', {
        'const counterNotes = "' .. cfg.layer_patterns.counter .. '"',
        'const counterVoice = "' .. (layer_voices.counter or 'triangle') .. '"',
        'const counter = n(counterNotes).scale(SCALE)'
          .. '.sound(counterVoice).gain(0.35).slow(2)' .. swing,
      })
    end
    if used.chords then
      add_layer('chords', {
        'const chordsNotes = "' .. cfg.layer_patterns.chords .. '"',
        'const chordsVoice = "' .. (layer_voices.chords or DEFAULT_CHORDS_VOICE)
          .. '"',
        'const chords = chord(chordsNotes).voicing().sound(chordsVoice)'
          .. '.gain(0.2)' .. (swing == '' and '.slow(2)' or '') .. swing,
      })
    end
  end
  lines[#lines + 1] = ''
  lines[#lines + 1] = GROUP_HEADINGS[4]
  for index, section in ipairs(cfg.sections) do
    local lead = section_lead(section, cfg.sections) .. swing
    local section_layers = {}
    for _, name in ipairs(LAYER_NAMES) do
      if masks[index][name] then
        section_layers[#section_layers + 1] = name
      end
    end
    if #section_layers > 0 then
      lines[#lines + 1] = 'const ' .. section .. ' = stack('
      lines[#lines + 1] = '  ' .. lead .. ', // lead'
      for layer_index, name in ipairs(section_layers) do
        lines[#lines + 1] = '  ' .. name
          .. (layer_index < #section_layers and ',' or '') .. ' // ' .. name
      end
      lines[#lines + 1] = ')'
    else
      lines[#lines + 1] = 'const ' .. section .. ' = ' .. lead
    end
  end
  lines[#lines + 1] = ''
  local arrange_at = #lines + 1
  lines[#lines + 1] = 'arrange('
  for index, section in ipairs(cfg.sections) do
    lines[#lines + 1] = '  [' .. cfg.cycles[index] .. ', ' .. section .. ']'
      .. (index < #cfg.sections and ',' or '')
  end
  lines[#lines + 1] = ')'
  if cfg.mixer ~= 'off' then
    local generated, gen_err = require('strdl.mixer').generate(lines, cfg.mixer, {})
    if not generated then
      return nil, fail('invalid_options', gen_err or 'scaffold mixer generation failed')
    end
    local out = { unpack(lines, 1, arrange_at - 1) }
    for _, mixer_line in ipairs(generated.lines) do
      out[#out + 1] = mixer_line
    end
    out[#out + 1] = ''
    for row = arrange_at, #lines do
      local line = lines[row]
      for _, section in ipairs(cfg.sections) do
        local mix_name = generated.mix_names[section]
        if mix_name then
          line = line:gsub('^(%s*%[%s*%d+%s*,%s*)' .. section .. '(%s*%])',
            '%1' .. mix_name .. '%2')
        end
      end
      out[#out + 1] = line
    end
    return out, nil
  end
  return lines, nil
end

--- Verify a generated mini-notation string literal.
---@param expression string Expression after `=`.
---@return boolean True when `expression` is a bounded mini-notation literal.
---@private
local function valid_mini(expression)
  local body = expression:match('^"([^"]+)"$')
  return body ~= nil and #body <= 128 and body:match(MINI_PATTERN) ~= nil
end

--- Accept one expression with or without the style's swing suffix.
---@param expression string Candidate expression after `=`.
---@param base string Canonical expression without `.swing(4)`.
---@return boolean True when the expression matches base or base .. SWING_SUFFIX.
---@private
local function swung_variant(expression, base)
  return expression == base or expression == base .. SWING_SUFFIX
end

--- Verify one generated const expression against its binding name.
---@param name string Declared binding name.
---@param expression string Expression after `=`.
---@param enabled_layers table<string,boolean> Layers declared so far.
---@param sections string[]|nil Active section names for positional lookup.
---@return boolean True when the expression matches the bounded grammar.
---@private
local function valid_expression(name, expression, enabled_layers, sections)
  -- Vetted effect suffixes from strdl.effects are allowed on pattern bindings
  -- only; constants, mini-notation and voice literals stay strictly bounded.
  if name ~= 'SCALE' and name ~= 'BPM' and name ~= 'BEATS'
    and not name:match('Notes$') and not name:match('Voice$') then
    local _, _, base = require('strdl.effects').effect_of(expression)
    expression = base
  end
  if name == 'SCALE' then
    local scale = expression:match('^"([%w#:%-]+)"$')
    return scale ~= nil and scale:match('^[%w#]+:[%w:]+$') ~= nil
  end
  if name == 'BPM' then
    local value = tonumber(expression:match('^(%d+)$'))
    return value ~= nil and value >= MIN_BPM and value <= MAX_BPM
  end
  if name == 'BEATS' then
    local value = tonumber(expression:match('^(%d+)$'))
    return value ~= nil and value >= MIN_BEATS and value <= MAX_BEATS
  end
  if name:match('Notes$') then
    return valid_mini(expression)
  end
  if name:match('Voice$') then
    local voice = expression:match('^"([%w_]+)"$')
    return voice ~= nil and VOICE_NAMES[voice] == true
  end
  if name == 'drums' then
    return swung_variant(expression, 's(drumsNotes)')
  end
  if name == 'bass' then
    for _, voice in ipairs(BASS_VOICES) do
      local base = 'n(bassNotes).scale(SCALE).transpose(-12)'
        .. '.sound("' .. voice .. '").gain(0.8)'
      if swung_variant(expression, base) then
        return true
      end
    end
    return false
  end
  if name == 'synth' then
    return swung_variant(expression,
      'n(synthNotes).scale(SCALE).sound("sawtooth").gain(0.25).slow(2)')
  end
  if name == 'counter' then
    return swung_variant(expression,
      'n(counterNotes).scale(SCALE).sound(counterVoice).gain(0.35).slow(2)')
  end
  if name == 'chords' then
    local base = 'chord(chordsNotes).voicing().sound(chordsVoice).gain(0.2)'
    return swung_variant(expression, base .. '.slow(2)')
      or expression == base .. SWING_SUFFIX
  end
  local section = name:match('^(%w+)Lead$')
  if not section or not section_position(sections, section) then
    section = name:match('^(%w+)$')
  end
  if not section or not section_position(sections, section) then
    return false
  end
  local lead = section_lead(section, sections)
  local swung = swung_variant(expression, lead)
  if swung then
    return true
  end
  local inner = expression:match('^stack%((.*)%)$')
  if not inner then
    return false
  end
  local rest
  if inner:sub(1, #lead) == lead then
    rest = inner:sub(#lead + 1)
  elseif inner:sub(1, #lead + #SWING_SUFFIX) == lead .. SWING_SUFFIX then
    rest = inner:sub(#lead + #SWING_SUFFIX + 1)
  else
    return false
  end
  if rest:sub(1, 2) ~= ', ' then
    return false
  end
  for token in rest:sub(3):gmatch('[^,]+') do
    local layer = token:match('^%s*(%w+)%s*$')
    if not layer or not enabled_layers[layer] then
      return false
    end
  end
  return true
end

--- Verify a `<var> = <var><chain>` effect reassignment line.
---@param line string Candidate line.
---@param var string Bound variable name.
---@return boolean True when the suffix is a registered effect chain.
---@private
local function valid_effect_line(line, var)
  local prefix = var .. ' = ' .. var
  if line:sub(1, #prefix) ~= prefix then
    return false
  end
  return require('strdl.effects').suffixes()[line:sub(#prefix + 1)] == true
end

--- Verify a marker-delimited global mixer block (ADR-0094).
---
--- Accepts the bounded `// @strdl mixer: begin <name>` ... `end` block
--- containing dry stems, numeric bus sends and `s("bus").n(id)` chains whose
--- suffixes come from the vetted effects library.
---@param lines string[] Candidate template lines.
---@param index number One-based index of the begin marker.
---@return table|nil Block descriptor `{ lines }` when valid, or nil.
---@private
local function valid_mixer_block(lines, index)
  if not lines[index]:match('^// @strdl mixer: begin [%w_%-]+$') then
    return nil
  end
  local valid_suffix = require('strdl.effects').valid_suffix
  local max_lines = require('strdl.mixer').MAX_BLOCK_LINES
  local block = { lines[index] }
  local mixes = {}
  local in_stack = false
  for row = index + 1, math.min(#lines, index + max_lines - 1) do
    local line = lines[row]
    if line == '// @strdl mixer: end' and not in_stack then
      block[#block + 1] = line
      return { lines = block, mixes = mixes }
    end
    local mix_name = line:match('^const ([%w_]+) = stack%($')
    if mix_name then
      mixes[mix_name] = true
      in_stack = true
    elseif in_stack and line == ')' then
      in_stack = false
    elseif in_stack then
      local numeric = '[%d%.]+'
      local slider = 'slider%(' .. numeric .. '%, 0%, 1%, ' .. numeric .. '%)'
      local valid = line:match('^  [%w_]+%.gain%(' .. numeric .. '%),?$')
        or line:match('^  [%w_]+%.gain%(' .. slider .. '%),?$')
        or line:match('^  [%w_]+%.bus%([%d]+%)%.busgain%(' .. numeric
          .. '%)%.dry%(0%),?$')
        or line:match('^  [%w_]+%.bus%([%d]+%)%.busgain%(' .. slider
          .. '%)%.dry%(0%),?$')
      if not valid then return nil end
    else
      local prefix = line:match('^s%("bus"%)%.n%(%d+%)')
      if not prefix then return nil, 'invalid bus line in mixer block' end
      local suffix = line:sub(#prefix + 1)
      local orbit = suffix:match('^%.orbit%(%d+%)')
      if orbit then suffix = suffix:sub(#orbit + 1) end
      if not valid_suffix(suffix) then
        return nil, require('strdl.effects').reject_reason(suffix)
      end
    end
    block[#block + 1] = line
  end
  return nil
end

--- Verify a multi-line `stack(...)` section block with instrument comments.
---
--- Expects `const <section> = stack(`, an indented lead line ending with
--- `, // lead`, one indented line per declared layer ending with
--- ` // <layer>` (comma on every line but the last), and a closing `)`.
---@param lines string[] Candidate template lines.
---@param index number One-based index of the `stack(` opening line.
---@param section string Section name being validated.
---@param enabled_layers table<string,boolean> Layers declared so far.
---@param bindings table|nil Validated declaration blocks for lead variables.
---@param sections string[]|nil Active section names for positional lookup.
---@return number|nil Number of lines in the block, or nil when malformed.
---@private
local function valid_comment_block(lines, index, section, enabled_layers, bindings, sections)
  local cursor = index + 1
  local lead = section_lead(section, sections)
  local accepted = {}
  if type(bindings) == 'table' and bindings[section .. 'Lead'] then
    accepted['  ' .. section .. 'Lead, // lead'] = true
  end
  for _, prefix in ipairs({ lead, lead .. SWING_SUFFIX }) do
    accepted['  ' .. prefix .. ', // lead'] = true
    local _, _, base = require('strdl.effects').effect_of(prefix)
    local bare = base == prefix and prefix or nil
    if bare then
      for suffix in pairs(require('strdl.effects').suffixes()) do
        accepted['  ' .. bare .. suffix .. ', // lead'] = true
      end
    end
  end
  if not accepted[lines[cursor]] then
    return nil
  end
  cursor = cursor + 1
  local seen = {}
  local count = 0
  local closed = false
  while cursor <= #lines and lines[cursor] ~= ')' and count <= #LAYER_NAMES do
    local code, label = lines[cursor]:match('^  (.+) // (%w+)$')
    local expression, comma = code or '', ''
    if expression:sub(-1) == ',' then
      expression = expression:sub(1, -2)
      comma = ','
    end
    local bare = select(3, require('strdl.effects').effect_of(expression))
    local name = bare and bare:match('^(%w+)$') or nil
    local known = vim.tbl_contains(LAYER_NAMES, name) and enabled_layers[name]
      or (type(bindings) == 'table' and bindings[name] ~= nil)
    if not name or name ~= label or seen[name] or not known then
      return nil
    end
    if comma == '' then
      if closed then return nil end
      closed = true
    elseif closed then
      return nil
    end
    seen[name] = true
    count = count + 1
    cursor = cursor + 1
  end
  if lines[cursor] ~= ')' or count == 0 or not closed then
    return nil
  end
  return cursor - index + 1
end

--- Check a candidate scaffold structurally without running Strudel.
---
--- Validates byte/line bounds, three `@strdl` metadata lines, `SCALE`/`BPM`/
--- `BEATS` constants, `setcpm(BPM/BEATS)`, decoupled motif and voice literals,
--- optional layer bindings, one to eight named section expressions and the
--- `arrange` block. No parser or runtime is used.
---@param lines string[] Candidate template lines.
---@return boolean True when the candidate matches the bounded scaffold shape.
---@return table|nil `invalid_template` error with a reason.
function M.validate(lines)
  if type(lines) ~= 'table' or #lines < 12 or #lines > MAX_LINES then
    return false, fail('invalid_template', 'scaffold has an invalid line count')
  end
  local bytes = 0
  for _, line in ipairs(lines) do
    if type(line) ~= 'string' or line:find('%c') then
      return false, fail('invalid_template', 'scaffold lines must be single-line strings')
    end
    bytes = bytes + #line + 1
  end
  if bytes > MAX_BYTES then
    return false, fail('invalid_template', 'scaffold exceeds ' .. MAX_BYTES .. ' bytes')
  end
  local prefixes = { '// @strdl title: ', '// @strdl tags: ', '// @strdl description: ' }
  for index, prefix in ipairs(prefixes) do
    if lines[index]:sub(1, #prefix) ~= prefix or #lines[index] == #prefix then
      return false, fail('invalid_template', 'scaffold metadata header is malformed')
    end
  end
  for _, constant in ipairs({ 'SCALE', 'BPM', 'BEATS' }) do
    local row = constant == 'SCALE' and 4 or (constant == 'BPM' and 5 or 6)
    local expression = lines[row]:match('^const ' .. constant .. ' = (.+)$')
    if not expression or not valid_expression(constant, expression, {}) then
      return false, fail('invalid_template', 'scaffold ' .. constant
        .. ' constant is malformed')
    end
  end
  if lines[7] ~= 'setcpm(BPM/BEATS)' then
    return false, fail('invalid_template', 'scaffold setcpm line is malformed')
  end
  local bindings = {}
  local enabled_layers = {}
  local mixer_lines = nil
  local mixer_mixes = {}
  local arrange_at = nil
  local headings_seen = 0
  local hint_seen = false
  local sections = {}
  for row, line in ipairs(lines) do
    if line == 'arrange(' then
      arrange_at = row
      break
    end
  end
  if not arrange_at then
    return false, fail('invalid_template', 'scaffold arrange block is malformed')
  end
  for row = arrange_at + 1, #lines do
    if lines[row] == ')' then
      break
    end
    local name = lines[row]:match('^  %[%d+, (%w+)%],?$')
    if name then
      name = name:gsub('Mix%d*$', '')
    end
    if not name or not valid_section_name(name) or vim.tbl_contains(sections, name)
        or #sections >= MAX_SECTIONS then
      return false, fail('invalid_template', 'scaffold section name is malformed')
    end
    sections[#sections + 1] = name
  end
  if #sections == 0 then
    return false, fail('invalid_template', 'scaffold arrange block is malformed')
  end
  local index = 8
  while index <= #lines do
    local line = lines[index]
    local advance = 1
    if line == '' then
      -- blank separator
    elseif vim.tbl_contains(GROUP_HEADINGS, line) then
      headings_seen = headings_seen + 1
    elseif line == HINT_LINE and not hint_seen
        and lines[index - 1] == GROUP_HEADINGS[1] then
      hint_seen = true
    elseif line == 'arrange(' then
      arrange_at = index
      break
    elseif line:sub(1, #'// @strdl mixer: begin ') == '// @strdl mixer: begin '
        and not mixer_lines then
      local block, block_reason = valid_mixer_block(lines, index)
      if not block then
        return false, fail('invalid_template',
          'scaffold mixer block is malformed: ' .. (block_reason or 'invalid line'))
      end
      mixer_lines = block.lines
      mixer_mixes = block.mixes
      advance = #block.lines
    elseif line:sub(1, 3) == '// ' and LAYER_COMMENTS[line:sub(4)]
        and (lines[index + 1] or ''):match('^const ' .. line:sub(4) .. 'Notes = ') then
      -- instrument separator comment immediately before its layer declarations
    elseif line:match('^const %w+ = stack%($') then
      local section = line:match('^const (%w+) = stack%($')
      local size = section and section_position(sections, section)
        and valid_comment_block(lines, index, section, enabled_layers,
          bindings, sections)
      if not size or bindings[section] then
        return false, fail('invalid_template', 'scaffold declaration '
          .. tostring(index) .. ' is malformed')
      end
      bindings[section] = { unpack(lines, index, index + size - 1) }
      advance = size
    elseif line:match('^// %w+ = %w+%.') then
      -- commented-out effect reassignment: effects are disabled
    elseif line:match('^// ') then
      return false, fail('invalid_template', 'unexpected comment in scaffold')
    else
      local name, expression = line:match('^const (%w+) = (.+)$')
      if not name then
        name, expression = line:match('^let (%w+) = (.+)$')
      end
      if not name or bindings[name]
          or not valid_expression(name, expression, enabled_layers, sections) then
        return false, fail('invalid_template', 'scaffold declaration '
          .. tostring(index) .. ' is malformed')
      end
      local next_line = lines[index + 1] or ''
      local commented = next_line:match('^// (.+)$')
      if line:match('^let ') and (valid_effect_line(next_line, name)
          or (commented and valid_effect_line(commented, name))) then
        bindings[name] = { line, next_line }
        advance = 2
      else
        bindings[name] = line
      end
      if vim.tbl_contains(LAYER_NAMES, name) then
        enabled_layers[name] = true
      end
    end
    index = index + advance
  end
  local has_layers = enabled_layers.drums or enabled_layers.bass
    or enabled_layers.synth or enabled_layers.counter or enabled_layers.chords
  local expected_headings = #GROUP_HEADINGS - 1 + (has_layers and 1 or 0)
  if headings_seen ~= expected_headings then
    return false, fail('invalid_template', 'scaffold group headings are malformed')
  end
  if not arrange_at or lines[#lines] ~= ')'
      or #lines - arrange_at + 1 ~= #sections + 2 then
    return false, fail('invalid_template', 'scaffold arrange block is malformed')
  end
  for offset, section in ipairs(sections) do
    local line = lines[arrange_at + offset]
    local cycles, name
    if line then
      cycles, name = line:match('^  %[(%d+), (%w+)%],?$')
    end
    local count = tonumber(cycles) or 0
    local valid_name = name == section
      or (name == section .. 'Mix' and mixer_mixes[name] == true)
    if not valid_name or count < 1 or count > MAX_CYCLES then
      return false, fail('invalid_template', 'scaffold arrange pair '
        .. section .. ' is malformed')
    end
  end
  -- Rebuild the canonical order from the validated bindings and compare it to
  -- the candidate so reordered or missing declarations are rejected explicitly.
  local expected = { unpack(lines, 1, 7) }
  --- Append one validated binding (a line or a declaration+effect block).
  ---@param value string|table|nil Binding stored by `M.validate`.
  ---@return boolean True when the binding exists and was appended.
  local function append_value(value)
    if type(value) == 'table' then
      for _, block_line in ipairs(value) do
        expected[#expected + 1] = block_line
      end
      return true
    elseif type(value) == 'string' then
      expected[#expected + 1] = value
      return true
    end
    return false
  end
  local function append_block(heading, names, hint, with_leads)
    expected[#expected + 1] = ''
    expected[#expected + 1] = heading
    if hint then
      expected[#expected + 1] = hint
    end
    for _, name in ipairs(names) do
      if with_leads and bindings[name .. 'Lead'] then
        append_value(bindings[name .. 'Lead'])
      end
      if not append_value(bindings[name]) then
        return false
      end
    end
    return true
  end
  local motif_names, voice_names, section_names = {}, {}, {}
  for _, section in ipairs(sections) do
    motif_names[#motif_names + 1] = section .. 'Notes'
    voice_names[#voice_names + 1] = section .. 'Voice'
    section_names[#section_names + 1] = section
  end
  if not append_block(GROUP_HEADINGS[1], motif_names,
      hint_seen and HINT_LINE or nil)
      or not append_block(GROUP_HEADINGS[2], voice_names) then
    return false, fail('invalid_template', 'scaffold motifs or voices are missing')
  end
  if has_layers then
    expected[#expected + 1] = ''
    expected[#expected + 1] = GROUP_HEADINGS[3]
    for _, name in ipairs(LAYER_NAMES) do
      if enabled_layers[name] then
        local layer_names = { name .. 'Notes' }
        if name == 'counter' or name == 'chords' then
          layer_names[#layer_names + 1] = name .. 'Voice'
        end
        layer_names[#layer_names + 1] = name
        expected[#expected + 1] = ''
        expected[#expected + 1] = LAYER_COMMENTS[name]
        for _, binding in ipairs(layer_names) do
          if not append_value(bindings[binding]) then
            return false, fail('invalid_template', 'scaffold layer declarations are missing')
          end
        end
      end
    end
  end
  if not append_block(GROUP_HEADINGS[4], section_names, nil, true) then
    return false, fail('invalid_template', 'scaffold sections are missing')
  end
  if mixer_lines then
    expected[#expected + 1] = ''
    for _, mixer_line in ipairs(mixer_lines) do
      expected[#expected + 1] = mixer_line
    end
  end
  if lines[arrange_at - 1] ~= '' then
    return false, fail('invalid_template', 'scaffold arrange separator is malformed')
  end
  for index = arrange_at - 1, #lines do
    expected[#expected + 1] = lines[index]
  end
  if #expected ~= #lines then
    return false, fail('invalid_template', 'scaffold has unexpected lines')
  end
  for index, line in ipairs(expected) do
    if line ~= lines[index] then
      return false, fail('invalid_template', 'scaffold declaration order is invalid')
    end
  end
  return true, nil
end

--- Check that a buffer can receive a scaffold edit.
---@param bufnr bufnr Target buffer.
---@return table|nil `invalid_bufnr` or `not_strudel` error.
---@private
local function check_buffer(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return fail('invalid_bufnr', 'scaffold requires a valid buffer')
  end
  if vim.bo[bufnr].filetype ~= 'strudel' then
    return fail('not_strudel', 'scaffold is only available in Strudel buffers')
  end
  return nil
end

--- Insert a validated scaffold into one Strudel buffer in one undo step.
---
--- `opts.lines` overrides the generated default; `opts.row` selects a
--- zero-based insertion row. Refusals emit a non-modal warning. Nothing is
--- evaluated and no session is touched.
---@param bufnr bufnr Target buffer.
---@param opts table|nil Options: `lines` and `row`.
---@return table|nil Result with `bufnr`, `changed`, `inserted_lines` and `row`.
---@return table|nil `invalid_bufnr`, `not_strudel` or `invalid_template` error.
function M.apply(bufnr, opts)
  local buf_err = check_buffer(bufnr)
  if buf_err then
    report(buf_err.message, 'warn')
    return nil, buf_err
  end
  local options = type(opts) == 'table' and opts or {}
  local lines = options.lines
  if lines == nil then
    lines = M.lines()
  end
  local valid, validate_err = M.validate(lines)
  if not valid then
    report(validate_err and validate_err.message or 'invalid scaffold', 'warn')
    return nil, validate_err
  end

  local row = options.row
  if type(row) ~= 'number' or row < 0 then
    local win = vim.fn.win_findbuf(bufnr)[1]
    row = win and vim.api.nvim_win_get_cursor(win)[1] - 1 or 0
  end
  row = math.floor(row)

  local win = vim.fn.win_findbuf(bufnr)[1]
  local cursor = win and vim.api.nvim_win_get_cursor(win) or nil
  vim.api.nvim_buf_set_lines(bufnr, row, row, false, lines)
  if win and cursor then
    pcall(vim.api.nvim_win_set_cursor, win, { row + 1, cursor[2] or 0 })
  end

  report('song scaffold inserted', 'info')
  return { bufnr = bufnr, changed = true, inserted_lines = #lines, row = row }, nil
end

--- Parse prompted BPM, beats and cycle values into bounded numbers.
---@param answers table Prompt answers keyed by option name.
---@return table|nil Parsed `{ bpm, beats_per_cycle, cycles }`, or nil on error.
---@return table|nil `invalid_options` error with a reason.
---@private
local function parse_numeric_answers(answers)
  local bpm = tonumber(answers.bpm)
  if not bpm or bpm % 1 ~= 0 or bpm < MIN_BPM or bpm > MAX_BPM then
    return nil, fail('invalid_options', 'BPM must be an integer from 40 to 240')
  end
  local beats = tonumber(answers.beats_per_cycle)
  if not beats or beats % 1 ~= 0 or beats < MIN_BEATS or beats > MAX_BEATS then
    return nil, fail('invalid_options', 'beats per cycle must be an integer from 1 to 8')
  end
  local cycles = {}
  for token in tostring(answers.cycles or ''):gmatch('%S+') do
    local count = tonumber(token)
    if not count or count % 1 ~= 0 or count < 1 or count > MAX_CYCLES then
      return nil, fail('invalid_options', 'section cycles must be integers from 1 to 64')
    end
    cycles[#cycles + 1] = count
  end
  if #cycles ~= #answer_sections(answers) then
    return nil, fail('invalid_options', 'enter one cycle count per section')
  end
  return { bpm = bpm, beats_per_cycle = beats, cycles = cycles }, nil
end

--- Append section-count and one name prompt per section to a step list.
---@param steps table[] Ordered prompt descriptors to extend.
---@param answers table Collected answers.
---@return nil Nothing; `steps` is mutated in place.
---@private
local function append_section_steps(steps, answers)
  steps[#steps + 1] = {
    key = 'section_count', kind = 'select',
    choices = { unpack(SECTION_COUNT_CHOICES) }, prompt = 'How many sections?',
  }
  for index, section in ipairs(answer_sections(answers)) do
    steps[#steps + 1] = {
      key = 'section_name_' .. index, kind = 'input',
      prompt = 'Name for section ' .. index .. ' (blank keeps ' .. section .. ')',
      default = section,
    }
  end
end

--- Build the ordered prompt descriptors for the interactive setup.
---
--- Both styles ask for a starting style, an instrument-preset count and that
--- many (or fewer, with `Done`) repeatable preset picks. Both styles then ask
--- for a section count and one name per section (empty keeps the positional
--- preset name). A bundled style asks for root, mode and BPM; `custom` asks
--- for density, musical details, cycles and, with the `custom` instrument
--- choice, per-section lead voices.
---@param answers table Answers collected so far, used to branch prompts.
---@return table[] Prompt descriptors with `key`, `kind`, `prompt` and choices/default.
---@private
local function prompt_steps(answers)
  local bundled = answers.style ~= nil and answers.style ~= 'custom'
  local chosen = answers.instrument_presets or {}
  local count = tonumber(answers.instrument_count) or 1
  local active_slot = #chosen + 1
  local stopped = answers.instrument_presets_done or answers.instrument_preset == 'custom'
  local steps = {
    { key = 'style', kind = 'select', choices = { unpack(STYLES) },
      prompt = 'Starting style' },
    { key = 'instrument_count', kind = 'select',
      choices = { unpack(INSTRUMENT_COUNT_CHOICES) },
      prompt = 'How many instrument presets?' },
  }
  local pick_choices = bundled and { unpack(BUNDLED_PRESET_CHOICES) }
    or { unpack(INSTRUMENT_PRESET_CHOICES) }
  if #chosen > 0 then
    pick_choices[#pick_choices + 1] = 'Done'
  end
  for slot = 1, count do
    local key = 'instrument_pick_' .. slot
    if stopped or slot ~= active_slot then
      steps[#steps + 1] = { key = key, kind = 'skip' }
    else
      steps[#steps + 1] = {
        key = key, kind = 'select', choices = pick_choices,
        prompt = 'Instrument preset (' .. slot .. '/' .. count .. ')',
      }
    end
  end
  if bundled then
    steps[#steps + 1] = {
      key = 'root', kind = 'select', choices = { unpack(ROOTS) }, prompt = 'Root note',
    }
    steps[#steps + 1] = {
      key = 'mode', kind = 'select', choices = { unpack(MODES) },
      prompt = 'Scale / mode',
    }
    local preset_bpm = STYLE_PRESETS[answers.style]
      and STYLE_PRESETS[answers.style].bpm or 120
    steps[#steps + 1] = {
      key = 'bpm', kind = 'input', prompt = 'Tempo (BPM 40-240)',
      default = tostring(preset_bpm),
    }
    append_section_steps(steps, answers)
    return steps
  end
  steps[#steps + 1] = {
    key = 'root', kind = 'select', choices = { unpack(ROOTS) }, prompt = 'Root note',
  }
  steps[#steps + 1] = {
    key = 'mode', kind = 'select', choices = { unpack(MODES) }, prompt = 'Scale / mode',
  }
  steps[#steps + 1] = {
    key = 'motifs', kind = 'select',
    choices = { 'simple', 'syncopated', 'polyrhythmic', 'progressive', 'climax' },
    prompt = 'Motif style',
  }
  steps[#steps + 1] = {
    key = 'density', kind = 'select', choices = { unpack(DENSITIES) },
    prompt = 'Instrument density',
  }
  steps[#steps + 1] = {
    key = 'arc', kind = 'select', choices = { unpack(ARCS) },
    prompt = 'Arrangement arc',
  }
  steps[#steps + 1] = {
    key = 'bpm', kind = 'input', prompt = 'Tempo (BPM 40-240)', default = '120',
  }
  steps[#steps + 1] = {
    key = 'beats_per_cycle', kind = 'select', choices = { unpack(BEATS_CHOICES) },
    prompt = 'Beats per cycle (4 = 4/4)',
  }
  append_section_steps(steps, answers)
  local sections = answer_sections(answers)
  local default_cycles = {}
  for index in ipairs(sections) do
    default_cycles[index] = tostring(CYCLES[((index - 1) % #CYCLES) + 1])
  end
  steps[#steps + 1] = {
    key = 'cycles', kind = 'input',
    prompt = 'Section cycles (' .. table.concat(sections, ' ') .. ')',
    default = table.concat(default_cycles, ' '),
  }
  if answers.instrument_preset == 'custom' then
    for _, section in ipairs(sections) do
      steps[#steps + 1] = {
        key = 'instrument_' .. section, kind = 'select',
        choices = { unpack(INSTRUMENTS) },
        prompt = 'Lead instrument for ' .. section,
      }
    end
  end
  if answers.density == nil or answers.density == 'custom' then
    steps[#steps + 1] = {
      key = 'layers', kind = 'select', choices = { unpack(LAYER_CHOICES) },
      prompt = 'Optional layers',
    }
  end
  steps[#steps + 1] = {
    key = 'harmony', kind = 'select', choices = { unpack(HARMONY_CHOICES) },
    prompt = 'Harmony layer (off / chords)',
  }
  steps[#steps + 1] = {
    key = 'hints', kind = 'select', choices = { 'off', 'on' },
    prompt = 'Live-coding hint comments (off / on)',
  }
  return steps
end

--- Recover the bundled style token from a scaffold's `@strdl tags` line.
---@param lines string[] Full buffer lines.
---@param start_row integer One-based scaffold start row.
---@return string Style id, or `'custom'` when no bundle is recorded.
---@private
local function buffer_style(lines, start_row)
  local tags = lines[start_row + 1] or ''
  for token in tags:gmatch('[^,%s]+') do
    if vim.tbl_contains(STYLES, token) and token ~= 'custom' then
      return token
    end
  end
  return 'custom'
end

--- Locate a scaffold's editable constants inside arbitrary buffer lines.
---
--- Scaffolds can be inserted at the cursor and hand-edited afterwards, so
--- detection uses the `@strdl` header triplet plus bounded prefix patterns
--- for SCALE/BPM/BEATS rather than requiring the full canonical grammar.
---@param lines string[] Buffer lines to search.
---@return table|nil Located scaffold metadata, or nil when absent.
---@private
local function locate_scaffold(lines)
  for start = 1, #lines - 7 do
    if lines[start]:sub(1, 17) == '// @strdl title: '
        and lines[start + 1]:sub(1, 16) == '// @strdl tags: '
        and lines[start + 2]:sub(1, 23) == '// @strdl description: ' then
      local scale_row, bpm_row, beats_row = start + 3, start + 4, start + 5
      local root, mode = (lines[scale_row] or '')
        :match('^const SCALE = "([%w#]+):([%w:]+)"$')
      local bpm = tonumber((lines[bpm_row] or ''):match('^const BPM = (%d+)$'))
      local beats = tonumber((lines[beats_row] or ''):match('^const BEATS = (%d+)$'))
      if root and mode and bpm and beats
          and bpm >= MIN_BPM and bpm <= MAX_BPM
          and beats >= MIN_BEATS and beats <= MAX_BEATS then
        local finish = math.min(#lines, start + MAX_LINES - 1)
        local chords_row, chords_notes
        for row = start + 6, finish do
          local value = lines[row]:match('^const chordsNotes = "([^"]+)"$')
          if value then
            chords_row, chords_notes = row, value
            break
          end
        end
        return {
          start_row = start, finish_row = finish,
          scale_row = scale_row, bpm_row = bpm_row, beats_row = beats_row,
          root = root, mode = mode, bpm = bpm, beats = beats,
          style = buffer_style(lines, start),
          chords_row = chords_row, chords_notes = chords_notes,
        }
      end
    end
  end
  return nil
end

--- Detect hand-edited chord symbols inside an existing scaffold.
---@param bufnr bufnr Buffer holding a scaffold.
---@return boolean True when `chordsNotes` differs from its key's progression.
---@private
local function has_hand_edited_chords(bufnr)
  local located = locate_scaffold(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  if not located or not located.chords_row then
    return false
  end
  local progression = M.chord_progression(located.root, located.mode, located.style)
  return located.chords_notes ~= progression
end

--- Build the shorter prompt sequence for retuning an existing scaffold.
---@param bufnr bufnr Buffer holding a valid scaffold.
---@param answers table Answers collected so far.
---@return table[] Prompt descriptors for root, mode, BPM and beats per cycle.
---@private
local function retune_steps(bufnr, answers)
  local steps = {
    { key = 'root', kind = 'select', choices = { unpack(ROOTS) }, prompt = 'Root note' },
    { key = 'mode', kind = 'select', choices = { unpack(MODES) }, prompt = 'Scale / mode' },
    { key = 'bpm', kind = 'input', prompt = 'Tempo (BPM 40-240)', default = '120' },
    { key = 'beats_per_cycle', kind = 'select', choices = { unpack(BEATS_CHOICES) },
      prompt = 'Beats per cycle (4 = 4/4)' },
  }
  if answers.chords_decision == nil and has_hand_edited_chords(bufnr) then
    steps[#steps + 1] = {
      key = 'chords_decision', kind = 'select',
      choices = { 'Keep', 'Update' },
      prompt = 'Update hand-edited chords to the new key?',
    }
  end
  return steps
end

--- Update only SCALE, BPM and BEATS in an existing valid scaffold.
---
--- Preserves every hand-edited `*Notes`, `*Voice`, layer and section line in
--- one undo step. No evaluation, consent, session start or config change.
---@param bufnr bufnr Target buffer holding a validated scaffold.
---@param opts table Bounded overrides: `root`, `mode`, `bpm`, `beats_per_cycle`.
---@param done callback|nil Called as `(result, err)` on completion.
---@return table|nil Result with `bufnr`, `changed` and `updated_lines`.
---@return table|nil `invalid_bufnr`, `not_strudel`, `no_scaffold` or
---   `invalid_options` error.
function M.retune(bufnr, opts, done)
  local finish = type(done) == 'function' and done or function() end
  local buf_err = check_buffer(bufnr)
  if buf_err then
    report(buf_err.message, 'warn')
    finish(nil, buf_err)
    return nil, buf_err
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local located = locate_scaffold(lines)
  if not located then
    local err = fail('no_scaffold', 'current buffer has no song scaffold')
    report(err.message, 'warn')
    finish(nil, err)
    return nil, err
  end
  if type(opts) ~= 'table' then
    local err = fail('invalid_options', 'retune options must be a table')
    report(err.message, 'warn')
    finish(nil, err)
    return nil, err
  end
  for key in pairs(opts) do
    if not ({ root = true, mode = true, bpm = true, beats_per_cycle = true,
      update_chords = true, style = true })[key] then
      local err = fail('invalid_options', 'unknown retune option: ' .. tostring(key))
      report(err.message, 'warn')
      finish(nil, err)
      return nil, err
    end
  end
  local normalized, norm_err = M.normalize_opts({
    root = opts.root or located.root,
    mode = opts.mode or located.mode,
    bpm = opts.bpm or located.bpm,
    beats_per_cycle = opts.beats_per_cycle or located.beats,
  })
  if not normalized then
    report(norm_err and norm_err.message or 'invalid options', 'warn')
    finish(nil, norm_err)
    return nil, norm_err
  end
  local overrides = {
    [located.scale_row] = 'const SCALE = "'
      .. normalized.root .. ':' .. normalized.mode .. '"',
    [located.bpm_row] = 'const BPM = ' .. normalized.bpm,
    [located.beats_row] = 'const BEATS = ' .. normalized.beats_per_cycle,
  }
  local chords_updated = false
  local chords_kept = false
  if located.chords_row then
    local style = opts.style or located.style
    local old_progression = M.chord_progression(located.root, located.mode, style)
    local hand_edited = located.chords_notes ~= old_progression
    local new_progression = M.chord_progression(normalized.root, normalized.mode, style)
    if hand_edited and opts.update_chords ~= true then
      chords_kept = true
    elseif new_progression and located.chords_notes ~= new_progression then
      overrides[located.chords_row] = 'const chordsNotes = "' .. new_progression .. '"'
      chords_updated = true
    end
  end
  local first_row = located.scale_row
  local last_row = math.max(located.beats_row,
    chords_updated and located.chords_row or located.beats_row)
  local block = {}
  for row = first_row, last_row do
    block[#block + 1] = overrides[row] or lines[row]
    if (overrides[row] or lines[row]):find('%c') then
      local err = fail('invalid_template', 'scaffold line contains control characters')
      report(err.message, 'warn')
      finish(nil, err)
      return nil, err
    end
  end
  for row, value in pairs(overrides) do
    lines[row] = value
  end
  if not locate_scaffold(lines) then
    local err = fail('invalid_template', 'retuned constants are malformed')
    report(err.message, 'warn')
    finish(nil, err)
    return nil, err
  end
  local win = vim.fn.win_findbuf(bufnr)[1]
  local cursor = win and vim.api.nvim_win_get_cursor(win) or nil
  vim.api.nvim_buf_set_lines(bufnr, first_row - 1, last_row, false, block)
  if win and cursor then
    pcall(vim.api.nvim_win_set_cursor, win, cursor)
  end
  local result = {
    bufnr = bufnr, changed = true, updated_lines = #block,
    chords_kept = chords_kept,
  }
  report('song tempo and key updated' .. (chords_kept
    and '; hand-edited chords kept' or ''), 'info')
  finish(result, nil)
  return result, nil
end

--- Rewrite only `const BPM` in an existing scaffold, with no prompts.
---@param bufnr bufnr Target buffer.
---@param bpm number|string New tempo in BPM (integer 40-240).
---@return table|nil Result with `bufnr`, `changed` and `updated_lines`.
---@return table|nil `invalid_bufnr`, `no_scaffold` or `invalid_options` error.
function M.set_tempo(bufnr, bpm)
  local buf_err = check_buffer(bufnr)
  if buf_err then
    report(buf_err.message, 'warn')
    return nil, buf_err
  end
  local located = locate_scaffold(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  if not located then
    local err = fail('no_scaffold', 'current buffer has no song scaffold')
    report(err.message, 'warn')
    return nil, err
  end
  local value = tonumber(bpm)
  if not value or value % 1 ~= 0 or value < MIN_BPM or value > MAX_BPM then
    local err = fail('invalid_options', 'BPM must be an integer from 40 to 240')
    report(err.message, 'warn')
    return nil, err
  end
  local row = located.bpm_row
  vim.api.nvim_buf_set_lines(bufnr, row - 1, row, false,
    { 'const BPM = ' .. value })
  report('scaffold tempo set to ' .. value .. ' BPM', 'info')
  return { bufnr = bufnr, changed = true, updated_lines = 1 }
end

--- Mute, unmute or toggle one optional layer or `all` layers in place.
---
--- Appends or removes a trailing `.gain(0)` on the layer's `const` expression,
--- leaving `stack(...)` references and hand-edited motifs intact.
---@param bufnr bufnr Target buffer.
---@param layer string Layer name from `LAYER_NAMES` or `'all'`.
---@param action string|nil `'toggle'` (default), `'on'` or `'off'`.
---@return table|nil Result with `bufnr`, `changed` and `updated_lines`.
---@return table|nil `invalid_bufnr`, `no_scaffold`, `no_layer` or
---   `invalid_options` error.
function M.toggle_layer(bufnr, layer, action)
  local buf_err = check_buffer(bufnr)
  if buf_err then
    report(buf_err.message, 'warn')
    return nil, buf_err
  end
  local requested = layer == 'all' and LAYER_NAMES or { layer }
  local mode = action == nil and 'toggle' or action
  if not vim.tbl_contains(LAYER_NAMES, layer) and layer ~= 'all' then
    local err = fail('invalid_options', 'unknown scaffold layer: ' .. tostring(layer))
    report(err.message, 'warn')
    return nil, err
  end
  if not vim.tbl_contains({ 'toggle', 'on', 'off' }, mode) then
    local err = fail('invalid_options', 'layer action must be toggle, on or off')
    report(err.message, 'warn')
    return nil, err
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local located = locate_scaffold(lines)
  if not located then
    local err = fail('no_scaffold', 'current buffer has no song scaffold')
    report(err.message, 'warn')
    return nil, err
  end
  local edits = {}
  for _, name in ipairs(requested) do
    for row = located.start_row + 6, located.finish_row do
      local expression = lines[row]:match('^const ' .. name .. ' = (.+)$')
      if expression then
        local muted = expression:sub(-8) == '.gain(0)'
        local should_mute = mode == 'off' or (mode == 'toggle' and not muted)
        if should_mute and not muted then
          edits[row] = 'const ' .. name .. ' = ' .. expression .. '.gain(0)'
        elseif not should_mute and muted then
          edits[row] = 'const ' .. name .. ' = ' .. expression:sub(1, -9)
        end
        break
      end
    end
  end
  if next(edits) == nil then
    local err = fail('no_layer', 'no matching scaffold layer declaration found')
    report(err.message, 'warn')
    return nil, err
  end
  local first_row, last_row
  for row in pairs(edits) do
    first_row = first_row and math.min(first_row, row) or row
    last_row = last_row and math.max(last_row, row) or row
  end
  local block = {}
  for row = first_row, last_row do
    block[#block + 1] = edits[row] or lines[row]
  end
  vim.api.nvim_buf_set_lines(bufnr, first_row - 1, last_row, false, block)
  report('scaffold layer updated: ' .. layer .. ' (' .. mode .. ')', 'info')
  return { bufnr = bufnr, changed = true, updated_lines = #block }
end

--- Cycle the harmony progression formula used by `chordsNotes` in place.
---@param bufnr bufnr Target buffer holding a scaffold with `chordsNotes`.
---@return table|nil Result with `bufnr`, `changed` and `style`.
---@return table|nil `invalid_bufnr`, `no_scaffold` or `no_chords` error.
function M.cycle_harmony(bufnr)
  local buf_err = check_buffer(bufnr)
  if buf_err then
    report(buf_err.message, 'warn')
    return nil, buf_err
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local located = locate_scaffold(lines)
  if not located then
    local err = fail('no_scaffold', 'current buffer has no song scaffold')
    report(err.message, 'warn')
    return nil, err
  end
  if not located.chords_row then
    local err = fail('no_chords', 'enable the chords layer before cycling harmony')
    report(err.message, 'warn')
    return nil, err
  end
  local choices = { 'custom', 'house', 'cinematic', 'ambient', 'jazz',
    'techno', 'breakbeat' }
  local current = vim.tbl_contains(choices, located.style) and located.style
    or 'custom'
  local index = 1
  for i, style in ipairs(choices) do
    if style == current then
      index = i
      break
    end
  end
  local next_style = choices[(index % #choices) + 1]
  local progression = M.chord_progression(located.root, located.mode, next_style)
  if not progression then
    local err = fail('invalid_options', 'no progression for the current key')
    report(err.message, 'warn')
    return nil, err
  end
  local tags = lines[located.start_row + 1]:gsub(', ' .. current .. '$', '')
  if next_style ~= 'custom' then
    tags = tags .. ', ' .. next_style
  end
  local replacement = { tags }
  for row = located.start_row + 2, located.chords_row - 1 do
    replacement[#replacement + 1] = lines[row]
  end
  replacement[#replacement + 1] = 'const chordsNotes = "' .. progression .. '"'
  vim.api.nvim_buf_set_lines(bufnr, located.start_row, located.chords_row,
    false, replacement)
  report('scaffold harmony: ' .. next_style .. ' (' .. progression .. ')', 'info')
  return { bufnr = bufnr, changed = true, style = next_style }
end

--- Resolve the canonical section name for one `arrange` entry.
---
--- Mixer-generated `<name>Mix` / `<name>Mix<N>` strips play on behalf of their
--- base bindings, so notices, the HUD and statuslines keep the base name.
---@param lines string[] Buffer lines.
---@param name string Token from an arrange entry.
---@return string Canonical section name.
---@private
local function canonical_section(lines, name)
  local base = name:match('^(%w+)Mix%d*$')
  if not base then
    return name
  end
  for _, line in ipairs(lines) do
    if line:match('^const ' .. base .. ' = ')
      or line:match('^let ' .. base .. ' = ') then
      return base
    end
  end
  return name
end

--- Parse the `arrange` timeline from a Strudel buffer.
---
--- Read-only and tolerant of hand edits: returns the `[cycles, name]` pairs in
--- order without requiring the rest of the buffer to match the generator.
---@param bufnr bufnr Target buffer.
---@return table[]|nil Ordered `{ cycles, name, start, row, name_col }` entries, or nil.
function M.arrange_sections(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local entries = {}
  local start = 0
  for index, line in ipairs(lines) do
    local cycles, name_start, name = line:match(
      '^%s*%[(%d+)%s*,%s*()([%w_]+)%s*%],?%s*$')
    local count = tonumber(cycles)
    if count and count >= 1 and count <= MAX_CYCLES then
      entries[#entries + 1] = {
        cycles = count, name = canonical_section(lines, name), start = start,
        row = index - 1, name_col = name_start - 1,
      }
      start = start + count
    end
  end
  return #entries > 0 and entries or nil
end

--- Resolve the active `arrange` section for a zero-based global cycle.
---@param bufnr bufnr Target buffer.
---@param cycle number|nil Zero-based cycle; defaults to 0.
---@return table|nil `{ section, index, cycles, position, total_cycles }`, or nil.
function M.section_at(bufnr, cycle)
  local entries = M.arrange_sections(bufnr)
  local at = tonumber(cycle) or 0
  if not entries or at < 0 or at % 1 ~= 0 then
    return nil
  end
  local total = entries[#entries].start + entries[#entries].cycles
  if at >= total then
    return nil
  end
  for index, entry in ipairs(entries) do
    if at >= entry.start and at < entry.start + entry.cycles then
      return {
        section = entry.name, index = index, cycles = entry.cycles,
        position = at - entry.start, total_cycles = total,
      }
    end
  end
  return nil
end

--- Resolve the active `arrange` section from a transport clock snapshot.
---
--- Uses `cps * time` as the estimated global cycle when both fields are
--- available; returns nil when the runtime clock is absent (never guesses 0).
---@param bufnr bufnr Target buffer.
---@param transport table|nil Clock snapshot with `cps` and `time`; defaults to
---   the cached `strdl.api.transport_snapshot()`.
---@return table|nil `{ section, index, cycles, position, total_cycles, cycle }`.
function M.live_section(bufnr, transport)
  local snapshot = transport
  if snapshot == nil then
    local ok, api = pcall(require, 'strdl.api')
    snapshot = ok and type(api.transport_snapshot) == 'function'
      and api.transport_snapshot() or nil
  end
  if type(snapshot) ~= 'table'
      or type(snapshot.cps) ~= 'number' or snapshot.cps <= 0
      or type(snapshot.time) ~= 'number' or snapshot.time < 0 then
    return nil
  end
  local cycle = math.floor(snapshot.time * snapshot.cps)
  local result = M.section_at(bufnr, cycle)
  if result then
    result.cycle = cycle
  end
  return result
end

--- Build provisional generator options from answers plus one highlighted choice.
---@param step_key string Active prompt key, or `'confirm'`.
---@param choice string|nil Highlighted option or typed value.
---@param answers table Answers collected so far.
---@return table|nil Provisional options for `M.generate`.
---@private
local function provisional_options(step_key, choice, answers)
  local sections = answer_sections(answers)
  if step_key and step_key:match('^section_name_')
      and type(choice) == 'string' and choice ~= '' then
    local slot = tonumber(step_key:sub(14))
    if slot and slot >= 1 and slot <= #sections then
      sections[slot] = choice
    end
  end
  local opts = { style = answers.style or 'custom', sections = sections }
  if opts.style == 'custom' then
    opts.root = answers.root
    opts.mode = answers.mode
    opts.motifs = answers.motifs
    if answers.motifs and MOTIF_ARCS[answers.motifs] then
      opts.motif_arc = answers.motifs
    end
    opts.density = answers.density
    opts.arc = answers.arc
    opts.bpm = tonumber(answers.bpm)
    opts.beats_per_cycle = tonumber(answers.beats_per_cycle)
    local instruments = {}
    for _, section in ipairs(sections) do
      instruments[section] = answers['instrument_' .. section]
    end
    opts.instruments = instruments
    opts.hints = answers.hints == 'on'
    if answers.layers then
      opts.layers = LAYER_MAP[answers.layers]
    elseif answers.density and answers.density ~= 'custom' then
      opts.layers = M.layers_for_density(answers.density)
    end
    if answers.harmony == 'chords' and opts.layers then
      opts.layers.chords = true
    end
  end
  local chosen = {}
  for _, name in ipairs(answers.instrument_presets or {}) do
    chosen[#chosen + 1] = name
  end
  if step_key and step_key:match('^instrument_pick_') and INSTRUMENT_PRESETS[choice] then
    chosen[#chosen + 1] = choice
  end
  if #chosen > 0 then
    opts.instruments, opts.layer_voices = voices_for_presets(chosen, sections)
  end
  if choice == nil then
    return opts
  end
  if step_key == 'style' then
    opts.style = choice
  elseif step_key == 'root' then
    opts.root = choice
  elseif step_key == 'mode' then
    opts.mode = choice
  elseif step_key == 'motifs' then
    if MOTIF_ARCS[choice] then
      opts.motif_arc = choice
    else
      opts.motifs = choice
    end
  elseif step_key == 'density' then
    opts.density = choice
    opts.layers = nil
  elseif step_key == 'arc' then
    opts.arc = choice
  elseif step_key == 'bpm' then
    opts.bpm = tonumber(choice)
  elseif step_key == 'beats_per_cycle' then
    opts.beats_per_cycle = tonumber(choice)
  elseif step_key == 'harmony' then
    opts.layers = opts.layers or {}
    opts.layers.chords = (choice == 'chords')
  elseif step_key == 'hints' then
    opts.hints = (choice == 'on')
  elseif step_key == 'layers' and LAYER_MAP[choice] then
    opts.layers = LAYER_MAP[choice]
  elseif step_key and step_key:match('^instrument_pick_')
      or step_key == 'instrument_count' then
    -- Collected preset voices were applied above.
  elseif step_key:match('^instrument_') then
    opts.instruments = opts.instruments or {}
    opts.instruments[step_key:sub(12)] = choice
  elseif step_key == 'cycles' then
    local cycles = {}
    for token in tostring(choice):gmatch('%S+') do
      cycles[#cycles + 1] = tonumber(token)
    end
    if #cycles == #sections then
      opts.cycles = cycles
    end
  end
  return opts
end

--- Render live preview lines for the highlighted wizard option.
---
--- Generates the provisional scaffold from the answers collected so far plus
--- `choice`, then keeps the informative lines (metadata, constants, motifs,
--- voices, layers, sections and mixer) for the floating preview pane.
---@param step_key string Active prompt key, or `'confirm'`.
---@param choice string|nil Highlighted option or typed value.
---@param answers table Answers collected so far.
---@return string[] Preview lines; never empty.
function M.preview_for_step(step_key, choice, answers)
  local lines = M.generate(provisional_options(step_key, choice, answers))
  if not lines then
    return { 'Preview unavailable for this value.' }
  end
  local out = {}
  for _, line in ipairs(lines) do
    if line ~= '' and not line:match('^// %-%-%-') and #out < 64 then
      out[#out + 1] = line
    end
  end
  return #out > 0 and out or { 'Empty preview.' }
end

--- Run the Neovim-prompted song setup wizard for one Strudel buffer.
---
--- In `create` mode (default) collects starting style, an instrument-preset
--- count and that many repeatable preset picks (assigned to successive
--- sections), then root, mode, motif style, tempo, beats per cycle, section
--- a section count and names, and optional per-section instruments and
--- layers in `custom` mode, before offering a confirm prompt and calling
--- `M.apply`.
--- In `retune` mode
--- prompts only for root, mode, tempo and beats per cycle, then calls
--- `M.retune` to update constants in place. Cancellation or invalid numeric
--- input never mutates the buffer and never changes config. `ui` is injectable
--- for deterministic specs.
---@param bufnr bufnr Target buffer.
---@param ui table|nil Injectable `select`/`input` functions (defaults to `vim.ui`).
---@param done callback|nil Called as `(result, err)` when finished or cancelled.
---@param mode string|nil `'create'` (default) or `'retune'`.
---@return boolean True when the prompt flow started; false on an immediate refusal.
function M.configure(bufnr, ui, done, mode)
  local finish = type(done) == 'function' and done or function() end
  local wizard_mode = mode == nil and 'create' or mode
  local buf_err = check_buffer(bufnr)
  if buf_err then
    report(buf_err.message, 'warn')
    finish(nil, buf_err)
    return false
  end
  if wizard_mode ~= 'create' and wizard_mode ~= 'retune' then
    local err = fail('invalid_options', 'unknown scaffold wizard mode')
    report(err.message, 'warn')
    finish(nil, err)
    return false
  end
  if wizard_mode == 'retune'
      and not locate_scaffold(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) then
    local err = fail('no_scaffold', 'current buffer has no valid song scaffold')
    report(err.message, 'warn')
    finish(nil, err)
    return false
  end
  local prompt_ui = type(ui) == 'table' and ui or {}
  local picker = require('strdl.scaffold_picker')
  local answers = {}
  local active_step_key = 'style'
  if type(prompt_ui.select) ~= 'function' then
    prompt_ui.select = function(choices, opts, callback)
      local items = {}
      for _, value in ipairs(choices) do
        items[#items + 1] = { label = tostring(value), value = value }
      end
      picker.open({
        title = ' ' .. tostring(opts.prompt or 'Strdl scaffold') .. ' ',
        choices = items,
        preview = function(choice)
          return M.preview_for_step(active_step_key, choice, answers)
        end,
        on_choice = callback,
        on_cancel = function() callback(nil) end,
      })
    end
  end
  if type(prompt_ui.input) ~= 'function' then
    prompt_ui.input = function(opts, callback)
      picker.open({
        title = ' ' .. tostring(opts.prompt or 'Strdl value') .. ' ',
        input = true,
        initial = tostring(opts.default or ''),
        preview = function(typed)
          return M.preview_for_step(active_step_key, typed, answers)
        end,
        on_choice = callback,
        on_cancel = function() callback(nil) end,
      })
    end
  end
  local win = vim.fn.win_findbuf(bufnr)[1]
  local row = win and vim.api.nvim_win_get_cursor(win)[1] - 1 or 0
  --- Resolve the active prompt sequence for the collected answers.
  ---@return table[] Ordered prompt descriptors.
  local function steps_for()
    return wizard_mode == 'retune' and retune_steps(bufnr, answers)
      or prompt_steps(answers)
  end

  --- Advance to the next prompt or finish with a generated insert.
  ---@param index integer One-based prompt index.
  ---@return nil Nothing; drives the prompt callbacks.
  local function next_step(index)
    local steps = steps_for()
    if index > #steps then
      if wizard_mode == 'retune' then
        local bpm = tonumber(answers.bpm)
        local beats = tonumber(answers.beats_per_cycle)
        if not bpm or bpm % 1 ~= 0 or bpm < MIN_BPM or bpm > MAX_BPM then
          local err = fail('invalid_options', 'BPM must be an integer from 40 to 240')
          report(err.message, 'warn')
          finish(nil, err)
          return
        end
        if not beats or beats % 1 ~= 0 or beats < MIN_BEATS or beats > MAX_BEATS then
          local err = fail('invalid_options', 'beats per cycle must be an integer from 1 to 8')
          report(err.message, 'warn')
          finish(nil, err)
          return
        end
        local label = answers.root:upper() .. ':' .. answers.mode .. ' at '
          .. bpm .. ' BPM, ' .. beats .. ' beats/cycle'
        active_step_key = 'confirm'
        prompt_ui.select({ 'Retune', 'Cancel' }, {
          prompt = 'Update ' .. label .. '?',
        }, function(choice)
          if choice ~= 'Retune' then
            report('scaffold wizard cancelled', 'info')
            finish(nil, fail('cancelled', 'scaffold wizard cancelled'))
            return
          end
          M.retune(bufnr, {
            root = answers.root, mode = answers.mode,
            bpm = bpm, beats_per_cycle = beats,
            update_chords = answers.chords_decision == 'Update' or nil,
          }, finish)
        end)
        return
      end
      local bundled = answers.style and answers.style ~= 'custom'
      local numeric, numeric_err
      if bundled then
        local bpm = tonumber(answers.bpm)
        if not bpm or bpm % 1 ~= 0 or bpm < MIN_BPM or bpm > MAX_BPM then
          numeric_err = fail('invalid_options', 'BPM must be an integer from 40 to 240')
        else
          numeric = { bpm = bpm }
        end
      else
        numeric, numeric_err = parse_numeric_answers(answers)
      end
      if numeric_err or not numeric then
        report(numeric_err and numeric_err.message or 'invalid numeric answers', 'warn')
        finish(nil, numeric_err)
        return
      end
      local sections = answer_sections(answers)
      local instruments = {}
      for _, section in ipairs(sections) do
        instruments[section] = answers['instrument_' .. section]
      end
      local options = {
        root = answers.root, mode = answers.mode, style = answers.style,
        bpm = numeric.bpm, sections = sections,
      }
      local chosen = answers.instrument_presets or {}
      if #chosen > 0 then
        options.instruments, options.layer_voices = voices_for_presets(chosen, sections)
      end
      if not bundled then
        if MOTIF_ARCS[answers.motifs] then
          options.motif_arc = answers.motifs
        else
          options.motifs = answers.motifs
        end
        options.arc = answers.arc
        options.density = answers.density
        options.beats_per_cycle = numeric.beats_per_cycle
        options.cycles = numeric.cycles
        if answers.instrument_preset == 'custom' then
          options.instruments = instruments
        end
        options.hints = answers.hints == 'on'
        options.layers = answers.layers and LAYER_MAP[answers.layers]
          or M.layers_for_density(answers.density) or {}
        if answers.harmony == 'chords' then
          options.layers.chords = true
        end
      end
      local lines, gen_err = M.generate(options)
      if not lines then
        report(gen_err and gen_err.message or 'invalid options', 'warn')
        finish(nil, gen_err)
        return
      end
      local preset_label = #chosen > 0 and table.concat(chosen, ' + ')
        or tostring(answers.instrument_preset)
      local label
      if bundled then
        label = answers.style .. ' in ' .. answers.root:upper() .. ':'
          .. answers.mode .. ' with ' .. preset_label
          .. ' instruments at ' .. numeric.bpm .. ' BPM'
      else
        label = answers.root:upper() .. ':' .. answers.mode .. ' ('
          .. answers.motifs .. ', ' .. answers.arc .. ') with '
          .. preset_label .. ' instruments at '
          .. numeric.bpm .. ' BPM, ' .. numeric.beats_per_cycle
          .. ' beats/cycle, layers: '
          .. tostring(answers.layers or answers.density)
      end
      local close_preview = type(prompt_ui.preview) == 'function'
        and prompt_ui.preview(lines) or function() end
      active_step_key = 'confirm'
      prompt_ui.select({ 'Insert', 'Cancel' }, {
        prompt = 'Insert ' .. label .. '?',
      }, function(choice)
        pcall(close_preview)
        if choice ~= 'Insert' then
          report('scaffold wizard cancelled', 'info')
          finish(nil, fail('cancelled', 'scaffold wizard cancelled'))
          return
        end
        local result, apply_err = M.apply(bufnr, { lines = lines, row = row })
        finish(result, apply_err)
      end)
      return
    end
    local step = steps[index]
    if step.kind == 'skip' then
      next_step(index + 1)
      return
    end
    --- Handle one answered prompt and continue or cancel.
    ---@param answer string|nil User answer; nil cancels the flow.
    ---@return nil Nothing; drives the prompt callbacks.
    local function on_answer(answer)
      if answer == nil then
        report('scaffold wizard cancelled', 'info')
        finish(nil, fail('cancelled', 'scaffold wizard cancelled'))
        return
      end
      local slot = step.key:match('^section_name_(%d+)$')
      if slot then
        local name = vim.trim(answer)
        if name == '' then
          answers[step.key] = default_section_name(tonumber(slot))
          next_step(index + 1)
          return
        end
        local earlier = {}
        for other = 1, tonumber(slot) - 1 do
          earlier['section_name_' .. other] = true
        end
        local duplicate = false
        for key in pairs(answers) do
          if earlier[key] and answers[key] == name then
            duplicate = true
            break
          end
        end
        if not valid_section_name(name) or duplicate then
          report('invalid or duplicate section name: ' .. name, 'warn')
          next_step(index)
          return
        end
        answers[step.key] = name
        next_step(index + 1)
        return
      end
      if answer == '' then
        report('scaffold wizard cancelled', 'info')
        finish(nil, fail('cancelled', 'scaffold wizard cancelled'))
        return
      end
      if step.key:match('^instrument_pick_') then
        if answer == 'Done' then
          answers.instrument_presets_done = true
        elseif answer == 'custom' then
          answers.instrument_preset = 'custom'
        else
          answers.instrument_presets = answers.instrument_presets or {}
          answers.instrument_presets[#answers.instrument_presets + 1] = answer
        end
      else
        answers[step.key] = answer
      end
      next_step(index + 1)
    end
    active_step_key = step.key
    if step.kind == 'select' then
      prompt_ui.select(step.choices, { prompt = step.prompt }, on_answer)
    else
      prompt_ui.input({ prompt = step.prompt, default = step.default }, on_answer)
    end
  end
  next_step(1)
  return true
end

return M
