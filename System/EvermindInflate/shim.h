#pragma once
#include <zlib.h>

// One raw DEFLATE stream. Reject trailing data, truncation, oversized output
// and accidental corruption before any model data reaches JavaScriptCore.
static inline int evermind_inflate(const unsigned char *input, unsigned int length,
                                   unsigned char *output, unsigned int expected,
                                   unsigned long checksum) {
    z_stream stream = {0};
    stream.next_in = (Bytef *)input;
    stream.avail_in = length;
    stream.next_out = output;
    stream.avail_out = expected;
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return 0;
    int status = inflate(&stream, Z_FINISH);
    inflateEnd(&stream);
    return status == Z_STREAM_END && stream.total_out == expected && stream.avail_in == 0
        && crc32(0, output, expected) == checksum;
}
