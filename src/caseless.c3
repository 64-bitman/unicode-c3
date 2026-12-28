module unicode::caseless @feat(!NO_UNICODE_CASE_FOLDING);

import unicode::encoding;
import unicode::casefolding;

enum CaselessMatchAlgorithm : char
{
	BASIC,        // Do not normalize the text
	CANONICAL,    // Normalize to NFD
	COMPATIBILITY // Normalize to NFKD
}
