<* Routines for caseless matching text *>
module unicode::caseless @feat(UNICODE_CASE_FOLDING & UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::normalize;
import unicode::casefolding;

<* As defined in Unicode section 3.13 *>
enum UnicodeCaselessMatch : char
{
	DEFAULT,
	CANONICAL,
	COMPATIBILITY,
	IDENTIFIER
}

struct UnicodeCaselessIterator (UnicodeIterator) <UnicodeNormalizeType TYPE, UnicodeCaselessMatch ALGORITHM>
{
	// See Unicode chapter 3 section 3.13.5
	UnicodeFoldIterator fiter1;
	UnicodeFoldIterator fiter2 @if(ALGORITHM == COMPATIBILITY);
	UnicodeNormalizer{TYPE} niter1;
	UnicodeNormalizer{TYPE} niter2;
	UnicodeNormalizer{TYPE} niter3 @if(ALGORITHM == COMPATIBILITY);
}

<*
 @param [&inout] allocator
 @param [&inout] view
 @return? UnicodeNormalizer{TYPE}.init!
*>
fn void? UnicodeCaselessIterator.init(
	&self,
	Allocator allocator,
	UnicodeView view
)
{
	$if ALGORITHM == DEFAULT:
		self.fiter1.init(view, FULL);
		return;
	$else

		UnicodeNormalizationForm form1 = NFD;
		UnicodeNormalizationForm form2 = NFD;
		UnicodeCaseFoldType type       = FULL;

		$if ALGORITHM == COMPATIBILITY:
			UnicodeNormalizationForm form3;

			form1 = NFD;
			form2 = form3 = NFKD;
		$endif

		$if ALGORITHM == IDENTIFIER:
			form2 = NFC;
			type = NFKC;
		$endif

		bool normalized = self.niter1.init_check(allocator, view, form1)!;

		if (normalized)
		{
			// View is already normalized
			self.fiter1.init(view, type);
		}
		else
		{
			self.fiter1.init(&self.niter1, type);
		}

		self.niter2.init(allocator, &self.fiter1, form2);

		$if ALGORITHM == COMPATIBILITY:
			self.fiter2.init(&self.niter2, FULL);
			self.niter3.init(allocator, &self.fiter2, form3);
		$endif
	$endif
}

<*
 @ensure unicode::codepoint_is_valid(return)
*>
fn Char32? UnicodeCaselessIterator.process(&self) @dynamic
{
	$switch ALGORITHM:
		$case DEFAULT:
			return self.fiter1.process();
		$case COMPATIBILITY:
			return self.niter3.process();
		$default:
			return self.niter2.process();
	$endswitch
}

<*
 Check if the two views are a caseless match, depending on "ALGORITHM". This
 will implicitly use the temp allocator. See Unicode chapter 3 section 3.13.5

 @param [&inout] view1
 @param [&inout] view2
 @return? UnicodeCaselessIterator{TYPE, ALGORITHM}.init!
 @return? UnicodeCaselessIterator{TYPE, ALGORITHM}.process!
*>
fn bool? match(
	UnicodeView view1,
	UnicodeView view2
) <UnicodeNormalizeType TYPE, UnicodeCaselessMatch ALGORITHM> => @pool()
{
	UnicodeCaselessIterator{TYPE, ALGORITHM} iter1;
	UnicodeCaselessIterator{TYPE, ALGORITHM} iter2;

	iter1.init(tmem, view1)!;
	iter2.init(tmem, view2)!;

	while (true)
	{
		Char32 cp1 = Char32::max;
		Char32 cp2 = Char32::max;

		@try_catch(cp1, iter1.process(), NO_MORE_ELEMENT)!;
		@try_catch(cp2, iter2.process(), NO_MORE_ELEMENT)!;

		if (cp1 != cp2) return false;

		if (cp1 == Char32::max) break;
	}
	return true;
}

module unicode::caseless @feat(TESTING & UNICODE_CASE_FOLDING
	& UNICODE_NORMALIZATION);

import unicode::encoding;
import unicode::utf8;

fn void test_default() @test
{
	test::@check(matches("", "", DEFAULT));
	test::@check(matches("Hello", "hELLO", DEFAULT));
	test::@check(matches("Stra\u00DFe", "STRASSE", DEFAULT));
	test::@check(matches("\uFB01N", "fin", DEFAULT));
	test::@check(matches("\u03A3\u03C2", "\u03C3\u03C3", DEFAULT)); // Sigmas
	test::@check(matches("\u212A", "k", DEFAULT)); // Kelvin sign

	test::@check(!matches("", "a", DEFAULT));
	test::@check(!matches("abc", "abd", DEFAULT));
	test::@check(!matches("abc", "abcd", DEFAULT)); // Prefix

	// No normalization
	test::@check(!matches("\u00C9", "e\u0301", DEFAULT));
}

fn void test_canonical() @test
{
	test::@check(matches("Hello", "hELLO", CANONICAL));
	test::@check(matches("\u00C9", "e\u0301", CANONICAL));

	// Needs NFD *before* folding, as U+0345 folds to a non-combining letter
	test::@check(
		matches("\u03B1\u0345\u0301", "\u03B1\u0301\u0345", CANONICAL)
	);
	test::@check(!matches("\u03B1\u0345\u0301", "\u03B1\u0301\u0345", DEFAULT));

	// Compatibility equivalents do not match
	test::@check(!matches("\u2460", "1", CANONICAL));
	test::@check(!matches("\uFF21", "a", CANONICAL));
}

fn void test_compatibility() @test
{
	test::@check(matches("\u00C9", "e\u0301", COMPATIBILITY));
	test::@check(matches("\u2460", "1", COMPATIBILITY));
	test::@check(matches("\uFF21", "a", COMPATIBILITY));
	test::@check(matches("\u00BD", "1\u20442", COMPATIBILITY));

	// NFKD gives "MHz", so a second fold is needed
	test::@check(matches("\u3392", "mhz", COMPATIBILITY));

	// Soft hyphen is kept
	test::@check(!matches("a\u00ADb", "ab", COMPATIBILITY));
}

fn void test_identifier() @test
{
	test::@check(matches("Hello", "hELLO", IDENTIFIER));
	test::@check(matches("\u00E9", "E\u0301", IDENTIFIER));
	test::@check(matches("\uFF21\u2460", "a1", IDENTIFIER));

	// Soft hyphen is removed
	test::@check(matches("a\u00ADb", "ab", IDENTIFIER));
	test::@check(matches("\u00AD", "", IDENTIFIER));

	test::@check(!matches("a_b", "ab", IDENTIFIER));
}

fn void test_iterator() @test
{
	test::@check(iterates_to("", (Char32[]){}, DEFAULT));
	test::@check(
		iterates_to("\u00C9\u00DF", (Char32[]){ 0x00E9, 's', 's' }, DEFAULT)
	);

	// Decomposed output
	test::@check(iterates_to("\u00C9", (Char32[]){ 'e', 0x0301 }, CANONICAL));

	test::@check(
		iterates_to("\u00DFH", (Char32[]){ 's', 's', 'h' }, COMPATIBILITY)
	);
	test::@check(
		iterates_to("\u3392", (Char32[]){ 'm', 'h', 'z' }, COMPATIBILITY)
	);

	// Composed output
	test::@check(iterates_to("E\u0301", (Char32[]){ 0x00E9 }, IDENTIFIER));
}

macro bool matches(
	String str1,
	String str2,
	UnicodeCaselessMatch $algorithm
) @local
{
	Utf8View view1;
	Utf8View view2;
	view1.init(str1);
	view2.init(str2);
	return match{EXACT, $algorithm}(&view1, &view2)!!;
}

macro bool iterates_to(
	String str,
	Char32[] want,
	UnicodeCaselessMatch $algorithm
) @local
{
	Utf8View view;
	view.init(str);
	@pool()
	{
		UnicodeCaselessIterator{EXACT, $algorithm} iter;
		iter.init(tmem, &view)!!;

		foreach (cp : want)
		{
			if (iter.process()!! != cp) return false;
		}

		// Nothing should be left over
		Char32? extra = iter.process();
		if (catch err = extra) return err == NO_MORE_ELEMENT;
		return false;
	};
}
