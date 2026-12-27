module unicode::normalize @feat(!NO_UNICODE_NORMALIZATION);

$featdef NO_UNICODE_NORMALIZATION;

import unicode::decompose;
import unicode::data @public;

bitstruct UnicodeNormalization : uint @private
{
	char ccc : 0..7; // Canonical combining class

	UnicodeDecomposeTag tag : 8..12;
	// Index and length into decomposition table
	ushort index : 13..26;
	ushort len : 27..31;
}
