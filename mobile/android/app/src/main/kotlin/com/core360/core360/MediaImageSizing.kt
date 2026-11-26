package com.core360.core360

/** BitmapFactory rounds non-power-of-two sampling down; round up to bound decoded memory. */
internal fun mediaSampleSize(width: Int, height: Int, limit: Int): Int {
    require(limit > 0)
    var sample = 1
    val longest = maxOf(width, height).toLong()
    while (longest > limit.toLong() * sample) sample *= 2
    return sample
}
