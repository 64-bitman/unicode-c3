<* Routines for caseless matching text *>
module unicode::caseless @feat(!NO_UNICODE_CASE_FOLDING);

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

struct UnicodeCaselessIterator (UnicodeIterator) <UnicodeNormalizeType TYPE>
{
	UnicodeCaselessMatch algorithm;
	UnicodeFoldIterator fiter;
	UnicodeNormalizer{TYPE} niter1;
	UnicodeNormalizer{TYPE} niter2;
}

typedef UnicodeExactCaselessIterator = UnicodeCaselessIterator{EXACT};
typedef UnicodeSSCaselessIterator = UnicodeCaselessIterator{STREAM_SAFE};

<*
 @param [&inout] allocator
 @param [inout] view
 @return? UnicodeNormalizer{TYPE}.init!
*>
fn void? UnicodeCaselessIterator.init(
	&self,
	Allocator allocator,
	UnicodeView view,
	UnicodeCaselessMatch algorithm
)
{
	bool normalized;

	self.algorithm = algorithm;

	if (algorithm == DEFAULT)
	{
		self.fiter.init(view, FULL);
		return;
	}

	UnicodeNormalizationForm form = NFD;
	UnicodeCaseFoldType type      = FULL;

	if (algorithm == COMPATIBILITY) form = NFKD;
	if (algorithm == IDENTIFIER) type = NFKC;

	normalized = self.niter1.init_check(allocator, view, form)!;

	if (normalized)
	{
		// View is already normalized
		self.fiter.init(view, type);
	}
	else
	{
		self.fiter.init(&self.niter1, type);
	}

	self.niter2.init(allocator, &self.fiter, form);
}

<*
 @ensure unicode::codepoint_is_valid(return)
*>
fn Char32? UnicodeCaselessIterator.process(&self) @dynamic
{
	return self.niter2.process();
}

module unicode::caseless @feat(TESTING);

import unicode::utf8;

fn void test() @test => @pool()
{
	Utf8View view;
	UnicodeCaselessIterator{EXACT} iter;

	view.init("ßHello world!");
	iter.init(tmem, &view, CANONICAL)!!;

	test::eq(iter.process()!!, 's');
	test::eq(iter.process()!!, 's');
	test::eq(iter.process()!!, 'h');
}
