package com.core360.core360

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaImageSizingTest {
    @Test fun smallImagesAreNotUpscaled() {
        assertEquals(1, mediaSampleSize(240, 320, 320))
    }
    @Test fun highResolutionPhotosBoundMemoryInEitherOrientation() {
        assertEquals(4, mediaSampleSize(12000, 9000, 4096))
        assertEquals(4, mediaSampleSize(9000, 12000, 4096))
    }
    @Test fun nearBoundaryDoesNotDecodeAnEightKImageAtFullSize() {
        assertEquals(2, mediaSampleSize(8191, 4000, 4096))
    }
    @Test fun thumbnailSamplesAreCompatibleWithLegacyBitmapFactory() {
        val sample = mediaSampleSize(6000, 4000, 320)
        assertEquals(0, sample and (sample - 1))
        assertTrue(6000 / sample <= 320)
    }
}
