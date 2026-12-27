module unicode::normalize @feat(!NO_UNICODE_NORMALIZATION);

$featdef NO_UNICODE_NORMALIZATION;

import unicode::decompose;
import unicode::encoding;
import unicode::data @public;

const char STREAM_SAFE_MAX = 30;
