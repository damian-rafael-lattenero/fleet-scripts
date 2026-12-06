# lang-detect.nu — the pure half of the English gate.
# lang-ok: detector input (the Spanish word lists are the gate's own data)
# Owner law 2026-11-06 and full sweep 2026-11-26: work products are English.
# This module answers whether a line, a basename or a file head still says
# Spanish. No IO here; scripts/langcheck.nu walks the disk and calls it.
#
# aliases: strict
# purity: strict

export type Word = string
export type Words = list<Word>
export type WordLine = string
export type WordLines = list<WordLine>
export type PatternText = string
export type NameText = string
export type StemText = string
export type Flag = bool

export const ACCENT: PatternText = '[áéíóúüñ¿¡]'

# Spanish in almost any context. Deliberately excluded: single letters and
# English look-alikes (no, o, y, es, son, la, el, de, con, sin, version,
# total, sidecar, leer).
export const UNIVOCAL: Words = [
    'que' 'para' 'por' 'porque' 'cuando' 'desde' 'hasta' 'también' 'tambien'
    'además' 'ademas' 'según' 'segun' 'código' 'codigo' 'opción' 'opcion'
    'función' 'funcion' 'archivo' 'archivos' 'mensaje' 'mensajes' 'usuario'
    'usuarios' 'solamente' 'entonces' 'devuelve' 'permite' 'hacer' 'tenemos'
    'puede' 'pueden' 'hay' 'esto' 'esta' 'estos' 'estas' 'aquí' 'aqui'
    'así' 'asi' 'través' 'traves' 'más' 'los' 'las' 'del' 'una' 'unos'
    'unas' 'sobre' 'entre' 'hola' 'correo' 'funciona'
]

# Words that make a basename Spanish (curated in the 2026-11-26 sweep).
export const NAME_WORDS: Words = [
    'mensajes' 'usuarios' 'archivo' 'archivos' 'estado' 'vigilia' 'huella'
    'ingesta' 'grupo' 'grupos' 'filas' 'buscar' 'limpiar' 'verifica' 'primer'
    'migracion' 'incidente' 'robustez' 'foco' 'reencarnacion' 'hoja' 'ruta'
    'brujula' 'mapa' 'diccionario' 'ecosistema' 'pendiente' 'tarea' 'salida'
    'entrada' 'linea' 'columna' 'obtener' 'cargar' 'guardar' 'escribir'
    'contar' 'corrida' 'adjuntos' 'huerfanas' 'viaje'
]

# A word with Unicode-aware boundaries, case-insensitive.
# pure
export def word-pattern [word: Word]: nothing -> PatternText {
    ('(?i)(?<![\wáéíóúüñ])(' + $word + ')(?![\wáéíóúüñ])')
}

# A line is Spanish when it carries an accent, or when two or more univocal
# Spanish words appear together: the unaccented pair is still caught.
# pure
export def spanish-line? [line: WordLine]: nothing -> Flag {
    if ($line =~ $ACCENT) { return true }
    let hits: Words = ($UNIVOCAL | where {|w| $line =~ (word-pattern $w) })
    ($hits | length) >= 2
}

# A basename is Spanish when it carries an accent or a curated Spanish word,
# alone or between separators (wipe-mensajes.nu, 00-hoja-de-ruta.md).
# pure
export def spanish-name? [name: NameText]: nothing -> Flag {
    let stem: StemText = ($name | path parse | get stem | str lowercase)
    if ($stem =~ $ACCENT) { return true }
    let hits: Words = ($NAME_WORDS | where {|w| $stem =~ ('(?i)(^|[-_.])(' + $w + ')([-_.]|$)') })
    not ($hits | is-empty)
}

# The escape hatch: a file that keeps Spanish on purpose says so in its head.
# pure
export def has-pragma? [head: WordLines]: nothing -> Flag {
    $head | any {|l| $l =~ 'lang-ok:' }
}

# One regex that narrows a file to candidate lines. Rust regex has no
# lookbehind, so the coarse pass uses consumer boundaries; the precise answer
# still comes from spanish-line?.
# pure
export def coarse-pattern []: nothing -> PatternText {
    let words: PatternText = ($UNIVOCAL | str join '|')
    ('(?i)((' + $ACCENT + ')|(^|[^\wáéíóúüñ])(' + $words + ')([^\wáéíóúüñ]|$))')
}
