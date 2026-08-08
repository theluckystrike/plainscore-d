/**
 * Readability formulae over a single shared tokenisation pass.
 *
 * All six formulae here are ratios of the same four counts — sentences, words,
 * syllables and letters — so they are computed from one $(D TextStats) value
 * rather than each re-reading the text. Two scores for the same passage can
 * then never disagree about how many sentences it had.
 *
 * The formulae are the published ones, written out in
 * $(D_INLINECODE plainscore.metrics) source so the constants can be checked
 * against a reference rather than trusted:
 *
 * $(UL
 *   $(LI Flesch reading ease: `206.835 - 1.015*(W/S) - 84.6*(Sy/W)`)
 *   $(LI Flesch-Kincaid grade: `0.39*(W/S) + 11.8*(Sy/W) - 15.59`)
 *   $(LI Gunning fog: `0.4*((W/S) + 100*(C/W))`)
 *   $(LI SMOG: `1.0430*sqrt(P*30/S) + 3.1291`)
 *   $(LI Coleman-Liau: `0.0588*L - 0.296*S100 - 15.8`)
 *   $(LI Automated readability index: `4.71*(L/W) + 0.5*(W/S) - 21.43`)
 * )
 *
 * A note on what these numbers are. Every one of them is a function of two
 * surface quantities — sentence length and word length — and nothing else. No
 * formula here reads a single word of vocabulary, so none of them can tell a
 * clear short sentence from a nonsensical one of the same shape. They are
 * useful as a comparison between drafts of the same passage, and misleading as
 * an absolute grade for one passage in isolation.
 */
module plainscore.metrics;

import std.math : sqrt;
import plainscore.tokenize : Token, words, sentenceCount;
import plainscore.syllable : syllables;

/// Counts taken from a passage in one pass. Every score is derived from these.
struct TextStats
{
    /// Sentences, at least 1 for any passage containing a word.
    size_t sentences;
    /// Words, excluding bare numerals.
    size_t words;
    /// Estimated syllables across all words.
    size_t syllables;
    /// Alphabetic characters across all words.
    size_t letters;
    /// Words estimated at three or more syllables.
    size_t polysyllables;

    /// True when the passage has enough content for a ratio to be defined.
    bool measurable() const @safe pure nothrow
    {
        return sentences > 0 && words > 0;
    }

    /// Words per sentence.
    double wordsPerSentence() const @safe pure nothrow
    {
        return measurable ? cast(double) words / sentences : double.nan;
    }

    /// Syllables per word.
    double syllablesPerWord() const @safe pure nothrow
    {
        return measurable ? cast(double) syllables / words : double.nan;
    }
}

/**
 * Counts sentences, words, syllables and letters in `text` in one pass.
 *
 * `polysyllables` counts words of three or more estimated syllables. Gunning
 * fog defines its "complex words" with exclusions — proper nouns, familiar
 * compounds, and words pushed to three syllables only by an `-ed` or `-es`
 * inflection. The first two need knowledge this library does not have and are
 * not applied; the third is handled upstream, because
 * $(D plainscore.syllable) already declines to count those inflections as
 * syllables. Treat $(D gunningFog) as the common simplified variant.
 */
TextStats analyse(scope const(char)[] text) @safe pure
{
    TextStats s;
    s.sentences = sentenceCount(text);
    foreach (Token t; words(text))
    {
        ++s.words;
        s.letters += t.letters;
        const size_t syl = syllables(t.text);
        s.syllables += syl;
        if (syl >= 3)
            ++s.polysyllables;
    }
    assert(s.syllables >= s.words, "every word contributes at least one syllable");
    assert(s.polysyllables <= s.words, "polysyllables are a subset of words");
    return s;
}

/**
 * Flesch reading ease. Higher is easier; roughly 0-100 for ordinary prose,
 * but the formula is unbounded and short simple sentences exceed 100.
 */
double fleschReadingEase(in TextStats s) @safe pure nothrow
{
    if (!s.measurable)
        return double.nan;
    return 206.835 - 1.015 * s.wordsPerSentence - 84.6 * s.syllablesPerWord;
}

/// Flesch-Kincaid grade level, in US school grades. Higher is harder.
double fleschKincaidGrade(in TextStats s) @safe pure nothrow
{
    if (!s.measurable)
        return double.nan;
    return 0.39 * s.wordsPerSentence + 11.8 * s.syllablesPerWord - 15.59;
}

/// Gunning fog index, the simplified variant described in $(D analyse).
double gunningFog(in TextStats s) @safe pure nothrow
{
    if (!s.measurable)
        return double.nan;
    const double complexRatio = cast(double) s.polysyllables / s.words;
    return 0.4 * (s.wordsPerSentence + 100.0 * complexRatio);
}

/**
 * SMOG index.
 *
 * SMOG was defined over a sample of 30 sentences and is unreliable on short
 * passages; the formula is applied to whatever it is given, so a two-sentence
 * input will produce a number that should not be believed.
 */
double smogIndex(in TextStats s) @safe pure nothrow
{
    if (!s.measurable)
        return double.nan;
    const double scaled = cast(double) s.polysyllables * 30.0 / s.sentences;
    return 1.0430 * sqrt(scaled) + 3.1291;
}

/// Coleman-Liau index. Uses letters rather than syllables, so it is unaffected
/// by the syllable heuristic.
double colemanLiau(in TextStats s) @safe pure nothrow
{
    if (!s.measurable)
        return double.nan;
    const double lettersPer100 = 100.0 * s.letters / s.words;
    const double sentencesPer100 = 100.0 * s.sentences / s.words;
    return 0.0588 * lettersPer100 - 0.296 * sentencesPer100 - 15.8;
}

/// Automated readability index. Counts letters, not the characters-including-
/// digits of the original definition, because bare numerals are not tokenised.
double automatedReadabilityIndex(in TextStats s) @safe pure nothrow
{
    if (!s.measurable)
        return double.nan;
    return 4.71 * (cast(double) s.letters / s.words) + 0.5 * s.wordsPerSentence - 21.43;
}

/// Every score for a passage, computed from one tokenisation pass.
struct Readability
{
    TextStats stats; ///
    double fleschReadingEase; ///
    double fleschKincaidGrade; ///
    double gunningFog; ///
    double smogIndex; ///
    double colemanLiau; ///
    double automatedReadabilityIndex; ///
}

/// Computes every score for `text`.
Readability score(scope const(char)[] text) @safe pure
{
    Readability r;
    r.stats = analyse(text);
    r.fleschReadingEase = fleschReadingEase(r.stats);
    r.fleschKincaidGrade = fleschKincaidGrade(r.stats);
    r.gunningFog = gunningFog(r.stats);
    r.smogIndex = smogIndex(r.stats);
    r.colemanLiau = colemanLiau(r.stats);
    r.automatedReadabilityIndex = automatedReadabilityIndex(r.stats);
    return r;
}

@safe unittest
{
    // A passage whose counts can be checked by hand, so the constants in every
    // formula above are verified against arithmetic rather than against another
    // implementation of the same formula.
    //   6 words, 2 sentences, 1 syllable each, 3 letters each.
    const auto s = analyse("The cat sat. The dog ran.");
    assert(s.words == 6);
    assert(s.sentences == 2);
    assert(s.syllables == 6);
    assert(s.letters == 18);
    assert(s.polysyllables == 0);
    assert(s.wordsPerSentence == 3.0);
    assert(s.syllablesPerWord == 1.0);
}

@safe unittest
{
    import std.math : isClose;
    const auto s = analyse("The cat sat. The dog ran.");
    // 206.835 - 1.015*3 - 84.6*1
    assert(isClose(fleschReadingEase(s), 119.19, 1e-9, 1e-9));
    // 0.39*3 + 11.8*1 - 15.59
    assert(isClose(fleschKincaidGrade(s), -2.62, 1e-9, 1e-9));
    // 0.4*(3 + 100*0)
    assert(isClose(gunningFog(s), 1.2, 1e-9, 1e-9));
    // 1.0430*sqrt(0) + 3.1291
    assert(isClose(smogIndex(s), 3.1291, 1e-9, 1e-9));
    // 0.0588*300 - 0.296*(200/6) - 15.8
    assert(isClose(colemanLiau(s), 0.0588 * 300.0 - 0.296 * (200.0 / 6.0) - 15.8, 1e-12, 1e-12));
    // 4.71*3 + 0.5*3 - 21.43
    assert(isClose(automatedReadabilityIndex(s), -5.8, 1e-9, 1e-9));
}

@safe unittest
{
    // Empty and word-free input must not divide by zero.
    import std.math : isNaN;
    const auto s = analyse("   \n  ");
    assert(!s.measurable);
    assert(isNaN(fleschReadingEase(s)));
    assert(isNaN(fleschKincaidGrade(s)));
    assert(isNaN(gunningFog(s)));
    assert(isNaN(smogIndex(s)));
    assert(isNaN(colemanLiau(s)));
    assert(isNaN(automatedReadabilityIndex(s)));
}

@safe unittest
{
    // Ordering on real prose, and one demonstration of where the formula fails.
    //
    // These are three readability benchmark excerpts, editorially banded as
    // "extremely difficult" (contract boilerplate), "standard for trained
    // technical readers" (API reference) and "easy, conversational plain
    // English" (blog post). Plain English beats both, as it must. But the
    // other two come out in the WRONG order, and that is not a defect in this
    // implementation — it is the formula working exactly as defined.
    const string legal =
        "The party of the first part shall indemnify and hold harmless the party of the " ~
        "second part against any and all claims arising consequent to the execution hereof.";
    const string technical =
        "The endpoint returns a JSON object containing the authentication token. Include " ~
        "this token in the Authorization header for subsequent requests.";
    const string casual =
        "Want to save more money each month? Start by tracking every dollar you spend for " ~
        "just one week. You'll be surprised where it all goes.";

    const auto sLegal = analyse(legal);
    const auto sTech = analyse(technical);
    assert(fleschReadingEase(analyse(casual)) > fleschReadingEase(sTech));
    assert(fleschReadingEase(analyse(casual)) > fleschReadingEase(sLegal));

    // The inversion, with the cause visible in the counts. Legal boilerplate is
    // one very long sentence built almost entirely from short words; the API
    // reference is two short sentences built from long ones. Flesch weights
    // syllables per word (84.6) far more heavily than words per sentence
    // (1.015), so the long sentence of short words wins.
    assert(sLegal.sentences == 1 && sTech.sentences == 2);
    assert(sLegal.wordsPerSentence > sTech.wordsPerSentence, "legal has the longer sentences");
    assert(sLegal.syllablesPerWord < sTech.syllablesPerWord, "but the shorter words");
    assert(fleschReadingEase(sLegal) > fleschReadingEase(sTech),
        "documented limitation: Flesch rates contract boilerplate easier than API prose");

    // And the two Flesch scales disagree with each other on this same pair,
    // which is worth knowing before treating them as one number in two units.
    // Reading ease weights syllables-per-word 83 times more heavily than
    // words-per-sentence (84.6 against 1.015); the grade formula weights it
    // only 30 times more (11.8 against 0.39). That is enough for the long
    // sentence of short words to be "easier" on one scale and "higher grade"
    // on the other at the same time.
    assert(fleschKincaidGrade(sLegal) > fleschKincaidGrade(sTech),
        "grade level calls the legal text harder while reading ease calls it easier");
    assert(fleschKincaidGrade(analyse(casual)) < fleschKincaidGrade(sLegal));
}

@safe unittest
{
    // Gunning fog, which counts long words directly rather than averaging
    // syllables, does put the two in the order a reader would expect. No single
    // formula here is right; disagreement between them is the signal.
    const string legal =
        "The party of the first part shall indemnify and hold harmless the party of the " ~
        "second part against any and all claims arising consequent to the execution hereof.";
    const string technical =
        "The endpoint returns a JSON object containing the authentication token. Include " ~
        "this token in the Authorization header for subsequent requests.";
    assert(gunningFog(analyse(legal)) > gunningFog(analyse(technical)));
    assert(colemanLiau(analyse(technical)) > colemanLiau(analyse(legal)),
        "Coleman-Liau sides with Flesch, because it also averages over word length");
}

@safe unittest
{
    // Splitting one long sentence in two must raise reading ease, because
    // words per sentence is the only term that changes.
    const string oneSentence =
        "Notwithstanding the proliferation of longitudinal studies examining the phenomenon, " ~
        "a consensus regarding its etiological determinants remains conspicuously absent.";
    const string twoSentences =
        "Many longitudinal studies have examined the phenomenon. Even so, no consensus has " ~
        "emerged about what causes it.";
    assert(fleschReadingEase(analyse(twoSentences)) > fleschReadingEase(analyse(oneSentence)));
    assert(analyse(oneSentence).sentences == 1);
    assert(analyse(twoSentences).sentences == 2);
}

@safe unittest
{
    // score() must agree with the individual functions exactly.
    const string text = "Take this medication twice daily with food. Do not exceed the stated dose.";
    const auto r = score(text);
    const auto s = analyse(text);
    assert(r.stats == s);
    assert(r.fleschReadingEase == fleschReadingEase(s));
    assert(r.fleschKincaidGrade == fleschKincaidGrade(s));
    assert(r.gunningFog == gunningFog(s));
    assert(r.smogIndex == smogIndex(s));
    assert(r.colemanLiau == colemanLiau(s));
    assert(r.automatedReadabilityIndex == automatedReadabilityIndex(s));
    assert(s.sentences == 2 && s.words == 13, "hand-counted: 7 words then 6 words");
}
