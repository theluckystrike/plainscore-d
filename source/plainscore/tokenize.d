/**
 * Tokenisation of English prose into sentences and words.
 *
 * Every readability formula in this library is a ratio built from three counts:
 * sentences, words and syllables. The counts are therefore the only part worth
 * arguing about, and they are computed once, here, so that two metrics taken
 * from the same text can never disagree about how long that text is.
 *
 * Input is decoded to `dchar` before scanning. That matters: a naive byte scan
 * treats the continuation bytes of a UTF-8 sequence as letters, so `naïve` and
 * a curly apostrophe both corrupt the letter count in ways that are invisible
 * until a ratio comes out wrong.
 *
 * The sentence splitter is small and its limits are documented rather than
 * hidden. It ends a sentence at `.`, `!` or `?` when the next character is
 * whitespace or the text ends, and it suppresses the break after a short list
 * of common abbreviations and after a single initial such as the `J.` in
 * `J. Smith`. It does not try to resolve genuinely ambiguous periods, because
 * they cannot be resolved without a model of the sentence.
 */
module plainscore.tokenize;

import std.uni : isAlpha, isNumber, isWhite, toLower;
import std.conv : to;

/// A word as found in the source text.
struct Token
{
    /// The word, lower-cased, with inner apostrophes and hyphens preserved.
    dstring text;
    /// Number of alphabetic characters in the word.
    size_t letters;
}

/// Abbreviations after which a period does not end a sentence.
private immutable dstring[] kAbbreviations = [
    "mr"d, "mrs"d, "ms"d, "dr"d, "prof"d, "sr"d, "jr"d, "st"d, "vs"d, "etc"d,
    "eg"d, "ie"d, "fig"d, "no"d, "vol"d, "pp"d, "approx"d, "inc"d, "ltd"d,
    "co"d, "dept"d, "univ"d,
];

private bool isAbbreviation(scope const(dchar)[] word) @safe pure nothrow
{
    if (word.length == 0 || word.length > 8)
        return false;
    if (word.length == 1 && isAlpha(word[0]))
        return true; // an initial, as in `J. Smith`
    foreach (a; kAbbreviations)
    {
        if (a.length != word.length)
            continue;
        bool same = true;
        foreach (i, c; word)
            if (toLower(c) != a[i]) { same = false; break; }
        if (same)
            return true;
    }
    return false;
}

private bool isApostrophe(dchar c) @safe pure nothrow
{
    return c == '\'' || c == '’';
}

private bool isWordChar(dchar c) @safe pure nothrow
{
    return isAlpha(c) || isNumber(c) || isApostrophe(c) || c == '-';
}

private bool isTerminator(dchar c) @safe pure nothrow
{
    return c == '.' || c == '!' || c == '?';
}

/**
 * Splits `text` into words.
 *
 * A word is a maximal run of letters, digits, apostrophes and hyphens, trimmed
 * of leading and trailing non-alphanumerics. Tokens holding no letter at all —
 * bare numerals such as `10,000` — are dropped, because syllable counting is
 * undefined for them and keeping them would silently deflate every
 * syllables-per-word ratio in the library.
 */
Token[] words(scope const(char)[] text) @safe pure
{
    const dstring s = text.to!dstring;
    Token[] result;
    size_t i = 0;
    while (i < s.length)
    {
        if (!isWordChar(s[i])) { ++i; continue; }
        const size_t start = i;
        while (i < s.length && isWordChar(s[i]))
            ++i;
        size_t a = start, b = i;
        while (a < b && !isAlpha(s[a]) && !isNumber(s[a])) ++a;
        while (b > a && !isAlpha(s[b - 1]) && !isNumber(s[b - 1])) --b;
        if (b <= a)
            continue;
        size_t letters = 0;
        foreach (c; s[a .. b])
            if (isAlpha(c)) ++letters;
        if (letters == 0)
            continue; // pure numeral
        dstring lowered;
        foreach (c; s[a .. b])
            lowered ~= toLower(c);
        result ~= Token(lowered, letters);
    }
    assert(result.length <= s.length + 1, "cannot yield more words than characters");
    return result;
}

/**
 * Counts sentences in `text`.
 *
 * Returns 1 for any text that contains a word but no terminal punctuation,
 * because every formula here divides by the sentence count and such a text is
 * one sentence rather than zero. Returns 0 only when there is no word at all.
 */
size_t sentenceCount(scope const(char)[] text) @safe pure
{
    const dstring s = text.to!dstring;
    size_t count = 0;
    bool sawWord = false;
    bool inWord = false;
    size_t wordStart = 0;
    for (size_t i = 0; i < s.length; ++i)
    {
        if (isWordChar(s[i]))
        {
            if (!inWord) { inWord = true; wordStart = i; }
            sawWord = true;
            continue;
        }
        const bool wasInWord = inWord;
        const size_t wordEnd = i;
        inWord = false;
        if (!isTerminator(s[i]))
            continue;
        size_t j = i; // collapse a run, so `?!` and `...` count once
        while (j + 1 < s.length && isTerminator(s[j + 1]))
            ++j;
        const bool followedByBreak = (j + 1 >= s.length) || isWhite(s[j + 1]);
        if (!followedByBreak) { i = j; continue; }
        const bool singlePeriod = (s[i] == '.') && (i == j);
        if (singlePeriod && wasInWord && isAbbreviation(s[wordStart .. wordEnd]))
        {
            i = j;
            continue;
        }
        ++count;
        i = j;
    }
    if (sawWord && count == 0)
        count = 1;
    assert(count == 0 || sawWord, "a sentence requires at least one word");
    return count;
}

@safe unittest
{
    auto w = words("The well-known editor didn't stop -- he wrote 10,000 words.");
    dstring[] got;
    foreach (t; w) got ~= t.text;
    assert(got == ["the"d, "well-known"d, "editor"d, "didn't"d, "stop"d, "he"d, "wrote"d, "words"d],
        "bare numerals dropped, inner punctuation kept, case folded");
}

@safe unittest
{
    auto w = words("didn't well-known naïve");
    assert(w[0].letters == 5, "didnt has five letters");
    assert(w[1].letters == 9, "well-known has nine letters and one hyphen");
    assert(w.length == 3 && w[2].letters == 5, "a non-ASCII word is one word of five letters");
}

@safe unittest
{
    // The curly apostrophe must behave exactly like the straight one.
    assert(words("don’t").length == 1, "curly apostrophe does not split a word");
    assert(words("don’t")[0].letters == 4);
}

@safe unittest
{
    assert(sentenceCount("One. Two! Three?") == 3);
    assert(sentenceCount("No terminator here") == 1, "text without punctuation is one sentence");
    assert(sentenceCount("") == 0, "empty text has no sentences");
    assert(sentenceCount("   \n  ") == 0, "whitespace only has no sentences");
}

@safe unittest
{
    assert(sentenceCount("Dr. Smith arrived. He was late.") == 2);
    assert(sentenceCount("J. R. Tolkien wrote it.") == 1);
    assert(sentenceCount("Take 5 mg, e.g. at noon. Then rest.") == 2);
}

@safe unittest
{
    assert(sentenceCount("Really?! Yes.") == 2, "a run of terminators ends one sentence");
    assert(sentenceCount("It ended... or did it?") == 2);
    assert(sentenceCount("The value 3.14 is fixed.") == 1, "a decimal point is not a full stop");
}
