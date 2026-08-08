/**
 * Syllable estimation for English words.
 *
 * Syllable count is the one input to Flesch, Flesch-Kincaid and SMOG that has
 * no exact definition available from the text alone: English orthography does
 * not encode it. Anything short of a pronunciation dictionary is an estimate,
 * so this module states its rules openly and ships tests for the cases it is
 * known to get wrong, rather than presenting a heuristic as a measurement.
 *
 * The rules, applied in order to each hyphen-separated part of a word:
 *
 * $(OL
 *   $(LI count maximal runs of `a e i o u y` as one syllable each;)
 *   $(LI if a part ends in `es`, drop one, unless the letter before it is a
 *        sibilant (`s x z` or `ch sh`), where the `es` is pronounced;)
 *   $(LI otherwise if a part ends in `ed`, drop one, unless the letter before
 *        it is `t` or `d`, where the `ed` is pronounced;)
 *   $(LI otherwise if a part ends in a silent `e`, drop one, unless the ending
 *        is a consonant plus `le`, as in `little`;)
 *   $(LI never return less than one syllable for a part containing a letter.)
 * )
 *
 * At most one of rules 2, 3 and 4 fires for a given part.
 */
module plainscore.syllable;

import std.uni : isAlpha, toLower;

private bool isVowel(dchar c) @safe pure nothrow
{
    return c == 'a' || c == 'e' || c == 'i' || c == 'o' || c == 'u' || c == 'y';
}

private bool isSibilantBefore(scope const(dchar)[] p) @safe pure nothrow
{
    // `p` is the part with the trailing `es` removed.
    if (p.length == 0)
        return false;
    const dchar last = p[$ - 1];
    if (last == 's' || last == 'x' || last == 'z')
        return true;
    if (p.length >= 2 && (last == 'h'))
    {
        const dchar prev = p[$ - 2];
        return prev == 'c' || prev == 's'; // `ch` or `sh`
    }
    return false;
}

/// Estimates the syllables in a single hyphen-free part.
private size_t syllablesInPart(scope const(dchar)[] raw) @safe pure nothrow
{
    dchar[] w;
    foreach (c; raw)
        if (isAlpha(c)) w ~= toLower(c);
    if (w.length == 0)
        return 0;

    size_t count = 0;
    bool prevVowel = false;
    foreach (c; w)
    {
        const bool v = isVowel(c);
        if (v && !prevVowel)
            ++count;
        prevVowel = v;
    }
    if (count == 0)
        return 1; // a letter cluster with no written vowel is still spoken

    if (count > 1 && w.length >= 3 && w[$ - 2] == 'e' && w[$ - 1] == 's')
    {
        if (!isSibilantBefore(w[0 .. $ - 2]))
            --count;
    }
    else if (count > 1 && w.length >= 3 && w[$ - 2] == 'e' && w[$ - 1] == 'd')
    {
        const dchar before = w[$ - 3];
        if (before != 't' && before != 'd')
            --count;
    }
    else if (count > 1 && w[$ - 1] == 'e')
    {
        const bool consonantLe = w.length >= 3 && w[$ - 2] == 'l' && !isVowel(w[$ - 3]);
        if (!consonantLe)
            --count;
    }

    assert(count >= 1, "a part containing a letter has at least one syllable");
    return count;
}

/**
 * Estimates the syllables in `word`.
 *
 * Hyphenated compounds are scored part by part and summed, so `well-known`
 * scores as `well` plus `known` rather than as one opaque string.
 */
size_t syllables(scope const(dchar)[] word) @safe pure nothrow
{
    size_t total = 0;
    size_t start = 0;
    for (size_t i = 0; i <= word.length; ++i)
    {
        if (i < word.length && word[i] != '-')
            continue;
        if (i > start)
            total += syllablesInPart(word[start .. i]);
        start = i + 1;
    }
    return total;
}

/// ditto
size_t syllables(scope const(char)[] word) @safe pure
{
    import std.conv : to;
    return syllables(word.to!dstring);
}

@safe unittest
{
    // One syllable, including the silent-e and consonant-cluster cases.
    assert(syllables("the") == 1);
    assert(syllables("make") == 1, "silent e");
    assert(syllables("code") == 1);
    assert(syllables("strength") == 1);
    assert(syllables("rhythm") == 1, "no written vowel still counts as one");
}

@safe unittest
{
    // The `le` exception: `little` keeps its final syllable, `make` does not.
    assert(syllables("little") == 2);
    assert(syllables("syllable") == 3);
    assert(syllables("whale") == 1, "vowel before le, so the e is silent");
}

@safe unittest
{
    // Suffix rules.
    assert(syllables("makes") == 1, "es after a non-sibilant is not a syllable");
    assert(syllables("wishes") == 2, "es after sh is spoken");
    assert(syllables("boxes") == 2, "es after x is spoken");
    assert(syllables("walked") == 1, "ed after k is not a syllable");
    assert(syllables("wanted") == 2, "ed after t is spoken");
    assert(syllables("needed") == 2, "ed after d is spoken");
    assert(syllables("red") == 1, "short word ending in ed is untouched");
}

@safe unittest
{
    // Multi-syllable words and compounds.
    assert(syllables("readability") == 5);
    assert(syllables("extension") == 3);
    assert(syllables("permission") == 3);
    assert(syllables("well-known") == 2, "hyphenated parts are summed");
    assert(syllables("didn't") == 1, "the apostrophe is not a letter");
}

@safe unittest
{
    // Documented failures. These assertions record what the heuristic DOES,
    // not what is correct, so that a future change to the rules is visible
    // rather than silent.
    assert(syllables("beyond") == 1, "known miss: correct is 2, y between vowels merges the run");
    assert(syllables("created") == 2, "known miss: correct is 3");
}
