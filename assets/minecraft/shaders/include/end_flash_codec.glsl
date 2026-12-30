#ifndef FAITHLESS_END_FLASH_CODEC_GLSL
#define FAITHLESS_END_FLASH_CODEC_GLSL

// Shared by core/position_tex.fsh (writer) and post/end_crystal_beam.fsh (reader).
//
// The sky's colour is left alone and the flash is described purely in the main target's ALPHA.
// Alpha holds one byte per pixel, so the data is spread over a repeating 4x2 pixel block:
//   0,1 = centre X (high, low)   2,3 = centre Y (high, low)
//   4,5 = radius (high, low)     6   = flash strength
//   7   = checksum of 0..6
// Centre and radius are stored in screen-relative units (-1..1), straight from the matrices,
// so every pixel of the flash writes bit-for-bit the same numbers.
// Each digit is 0..127 and stored as alpha 64..191, which keeps it clear of
// fully opaque geometry (255) and the End Crystal beam marker (12).

const int FLASH_BASE  = 64;
const int FLASH_SALT  = 101;                // stops random alpha passing the checksum
const float FLASH_CENTRE_BIAS  = 8.0;       // lets the centre sit off screen
const float FLASH_CENTRE_SCALE = 1024.0;
const float FLASH_RADIUS_SCALE = 1024.0;

#endif
