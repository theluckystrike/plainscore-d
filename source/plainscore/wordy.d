/**
 * Detection of wordy phrases that have a shorter, plainer equivalent.
 *
 * Readability formulae measure sentence length and word length and nothing
 * else, which means they can tell you a passage is heavy but not where the
 * weight is. This module is the complementary half: it locates specific
 * phrases and offers the shorter form, so a score can be acted on rather than
 * only reported.
 *
 * $(B What this module does not do.) It does not claim a score change for any
 * rewrite. A phrase substitution has no context-free effect on a readability
 * score, because Flesch reading ease is a function of words per sentence and
 * syllables per word — so the same swap moves the score by different amounts
 * in different sentences, and can move it in either direction. Replacing
 * `utilize` with `use` shortens the sentence by two syllables and raises the
 * score; replacing `due to the fact that` with `because` removes four short
 * words and raises the syllables-per-word average, which lowers it. Both
 * rewrites are still improvements. Score the sentence before and after with
 * $(D plainscore.metrics) if you want the number for your actual text.
 *
 * The phrase list is editorial plain-English advice, not a measurement, and is
 * documented as such.
 */
module plainscore.wordy;

import std.uni : isAlpha, isNumber, toLower;
import std.conv : to;

/// The kind of wordiness a pattern describes.
enum Category
{
    /// A long phrase with a one-word equivalent: `in order to` -> `to`.
    wordyToConcise,
    /// An inflated verb with a plain one: `commence` -> `start`.
    jargonToPlain,
    /// A Latinate word with a shorter Germanic equivalent: `prior to` -> `before`.
    latinToGermanic,
    /// A phrase saying the same thing twice: `past history` -> `history`.
    redundantPair,
    /// An intensifier adding nothing: `absolutely essential` -> `essential`.
    adverbTrim,
    /// A double negative stating a positive: `not infrequently` -> `often`.
    negativeToPositive,
    /// A throat-clearing clause that can be cut: `it is important to note that`.
    clausalFiller,
    /// A vague quantity with a concrete one: `a significant number of individuals`.
    abstractionToConcrete,
}

/// One wordy phrase found in a text.
struct Finding
{
    /// The matched phrase, as written in the source (original casing).
    string phrase;
    /// The suggested plainer form.
    string replacement;
    /// What kind of wordiness this is.
    Category category;
    /// Index of the match in the decoded text, counted in code points.
    size_t index;
    /// Number of words the matched phrase spans.
    size_t wordSpan;
}

private struct Pattern
{
    string phrase;
    string replacement;
    Category category;
}

/**
 * The phrase list.
 *
 * Ordered longest-first so that longest-match-wins is a property of the scan
 * rather than a thing the caller has to arrange. The ordering is asserted by a unit test
 * rather than left as a convention.
 */
private immutable Pattern[] kPatterns = [
    Pattern("a significant number of individuals", "many people", Category.abstractionToConcrete),
    Pattern("in other words it means that",        "meaning", Category.clausalFiller),
    Pattern("it is important to note that",        "", Category.clausalFiller),
    Pattern("there are many reasons that",         "many reasons", Category.clausalFiller),
    Pattern("in spite of the fact that",           "although", Category.wordyToConcise),
    Pattern("at this point in time",               "now", Category.wordyToConcise),
    Pattern("give consideration to",               "consider", Category.wordyToConcise),
    Pattern("absolutely essential",                "essential", Category.adverbTrim),
    Pattern("due to the fact that",                "because", Category.wordyToConcise),
    Pattern("a large number of",                   "many", Category.wordyToConcise),
    Pattern("in the event that",                   "if", Category.wordyToConcise),
    Pattern("really quite good",                   "good", Category.adverbTrim),
    Pattern("not infrequently",                    "often", Category.negativeToPositive),
    Pattern("close proximity",                     "proximity", Category.redundantPair),
    Pattern("make a decision",                     "decide", Category.wordyToConcise),
    Pattern("each and every",                      "each", Category.redundantPair),
    Pattern("future plans",                        "plans", Category.redundantPair),
    Pattern("past history",                        "history", Category.redundantPair),
    Pattern("subsequently",                        "then", Category.latinToGermanic),
    Pattern("in order to",                         "to", Category.wordyToConcise),
    Pattern("very unique",                         "unique", Category.adverbTrim),
    Pattern("is able to",                          "can", Category.wordyToConcise),
    Pattern("not unlike",                          "like", Category.negativeToPositive),
    Pattern("ascertain",                           "find out", Category.jargonToPlain),
    Pattern("terminate",                           "end", Category.jargonToPlain),
    Pattern("commence",                            "start", Category.jargonToPlain),
    Pattern("endeavor",                            "try", Category.jargonToPlain),
    Pattern("leverage",                            "use", Category.jargonToPlain),
    Pattern("numerous",                            "many", Category.latinToGermanic),
    Pattern("prior to",                            "before", Category.latinToGermanic),
    Pattern("utilize",                             "use", Category.jargonToPlain),
];

private bool isWordChar(dchar c) @safe pure nothrow
{
    return isAlpha(c) || isNumber(c) || c == '\'' || c == '’';
}

private size_t wordSpanOf(string phrase) @safe pure nothrow
{
    size_t n = 1;
    foreach (char c; phrase)
        if (c == ' ') ++n;
    return n;
}

/**
 * Finds every wordy phrase in `text`.
 *
 * Matching is case-insensitive and respects word boundaries, so `utilize`
 * matches in `Utilize this` but not inside `utilizes`. Matches never overlap:
 * at any position the longest pattern wins, and the scan resumes after it.
 * Findings are returned in the order they appear.
 */
Finding[] findWordyPhrases(scope const(char)[] text) @safe pure
{
    const dstring src = text.to!dstring;
    dstring lower;
    foreach (c; src)
        lower ~= toLower(c);

    Finding[] found;
    size_t i = 0;
    while (i < lower.length)
    {
        if (i > 0 && isWordChar(lower[i - 1])) { ++i; continue; }
        if (!isWordChar(lower[i])) { ++i; continue; }
        size_t matched = 0;
        foreach (p; kPatterns)
        {
            const dstring needle = p.phrase.to!dstring;
            if (i + needle.length > lower.length)
                continue;
            if (lower[i .. i + needle.length] != needle)
                continue;
            const size_t after = i + needle.length;
            if (after < lower.length && isWordChar(lower[after]))
                continue;
            found ~= Finding(src[i .. after].to!string, p.replacement, p.category,
                             i, wordSpanOf(p.phrase));
            matched = needle.length;
            break; // patterns are ordered longest-first, so this is the longest match
        }
        if (matched > 0)
            i += matched;
        else
        {
            while (i < lower.length && isWordChar(lower[i]))
                ++i;
        }
    }
    assert(found.length <= lower.length + 1, "cannot find more phrases than characters");
    return found;
}

/**
 * The share of words in `text` that sit inside a flagged phrase, from 0 to 1.
 *
 * This is a property of this phrase list and this text, not a general measure
 * of writing quality. It is here because it is the cheapest way to compare two
 * drafts of the same passage.
 */
double wordinessRatio(scope const(char)[] text) @safe pure
{
    import plainscore.tokenize : words;
    const size_t total = words(text).length;
    if (total == 0)
        return double.nan;
    size_t inPhrases = 0;
    foreach (f; findWordyPhrases(text))
        inPhrases += f.wordSpan;
    if (inPhrases > total)
        inPhrases = total;
    return cast(double) inPhrases / total;
}

@safe unittest
{
    // The list must be ordered longest-first, because the scan relies on it
    // to implement longest-match-wins by taking the first hit.
    foreach (i; 1 .. kPatterns.length)
        assert(kPatterns[i - 1].phrase.length >= kPatterns[i].phrase.length,
            "kPatterns must be ordered longest phrase first");
}

@safe unittest
{
    auto f = findWordyPhrases("We utilize the tool in order to save time.");
    assert(f.length == 2);
    assert(f[0].phrase == "utilize" && f[0].replacement == "use");
    assert(f[0].category == Category.jargonToPlain);
    assert(f[1].phrase == "in order to" && f[1].replacement == "to");
    assert(f[1].wordSpan == 3);
    assert(f[0].index < f[1].index, "findings are returned in source order");
}

@safe unittest
{
    // Word boundaries: an inflected form is not the pattern.
    assert(findWordyPhrases("The system utilizes memory.").length == 0);
    assert(findWordyPhrases("Terminated early.").length == 0);
    assert(findWordyPhrases("Terminate early.").length == 1);
}

@safe unittest
{
    // Case is ignored, and the original casing is reported back.
    auto f = findWordyPhrases("Utilize it.");
    assert(f.length == 1);
    assert(f[0].phrase == "Utilize", "the source casing is preserved in the finding");
    assert(f[0].replacement == "use");
}

@safe unittest
{
    // Longest match wins and the scan does not re-match inside it.
    auto f = findWordyPhrases("In spite of the fact that we tried.");
    assert(f.length == 1, "the long phrase must win over any shorter one inside it");
    assert(f[0].replacement == "although");
}

@safe unittest
{
    // A filler clause has an empty replacement, meaning "delete it".
    auto f = findWordyPhrases("It is important to note that the build passed.");
    assert(f.length == 1);
    assert(f[0].category == Category.clausalFiller);
    assert(f[0].replacement == "", "an empty replacement means cut the phrase");
}

@safe unittest
{
    import std.math : isClose, isNaN;
    // 9 words, 3 of them inside `in order to`.
    assert(isClose(wordinessRatio("We tried in order to finish the second draft"), 3.0 / 9.0));
    assert(wordinessRatio("Short clean sentence.") == 0.0);
    assert(isNaN(wordinessRatio("   ")));
}

@safe unittest
{
    // Rewriting a passage by hand must reduce the ratio to zero, and must not
    // change what the tokeniser thinks a word is.
    import plainscore.tokenize : words;
    const string before = "Due to the fact that we utilize numerous tools, we make a decision slowly.";
    const string after = "Because we use many tools, we decide slowly.";
    assert(findWordyPhrases(before).length == 4);
    assert(findWordyPhrases(after).length == 0);
    assert(wordinessRatio(after) == 0.0);
    assert(words(after).length == 8);
}
