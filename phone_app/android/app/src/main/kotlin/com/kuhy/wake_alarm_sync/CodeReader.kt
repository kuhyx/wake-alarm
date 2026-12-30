package com.kuhy.wake_alarm_sync

import com.google.zxing.BarcodeFormat
import com.google.zxing.Binarizer
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.MultiFormatReader
import com.google.zxing.NotFoundException
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.Result
import com.google.zxing.common.BitArray
import com.google.zxing.common.BitMatrix
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.multi.GenericMultipleBarcodeReader

/**
 * Finds every bar code and QR code in one camera frame, with ZXing: free
 * software that needs neither Play services nor a network.
 *
 * No Android types in here, so `CodeReaderTest` runs on the PC.
 */
class CodeReader {
    private val reader = GenericMultipleBarcodeReader(MultiFormatReader())

    /**
     * The texts of all codes in a [width] x [height] brightness plane whose
     * rows are [stride] bytes apart.
     *
     * A bar code is only seen along the rows, so the frame is read as it is and
     * a quarter turn on. That covers a pack held either way up, and it is why
     * the caller need not know how the sensor is mounted.
     */
    fun read(luma: ByteArray, stride: Int, width: Int, height: Int): List<String> {
        val asIs = PlanarYUVLuminanceSource(luma, stride, height, 0, 0, width, height, false)
        val turned = PlanarYUVLuminanceSource(
            quarterTurn(luma, stride, width, height), height, width, 0, 0, height, width, false,
        )
        return (decode(asIs, ANY_CODE) + decode(turned, BAR_CODES)).flatMap(::texts).distinct()
    }

    private fun decode(frame: LuminanceSource, hints: Map<DecodeHintType, Any>): List<Result> =
        try {
            reader.decodeMultiple(BinaryBitmap(SpotBinarizer(frame)), hints).toList()
        } catch (_: NotFoundException) {
            emptyList()
        } catch (_: RuntimeException) {
            // ZXing can trip over its own indexes on a garbled code. The next
            // frame is a quarter second away; a crash here would end the session.
            emptyList()
        }

    /**
     * Judges every pixel against its own surroundings. ZXing itself does so
     * only for QR codes; for bar codes it takes one limit for the whole row,
     * and a white label on a grey table then breaks up. Measured on made-up
     * frames (2026-12-30), this also reads more blurred and more dark ones.
     */
    private class SpotBinarizer(source: LuminanceSource) : Binarizer(source) {
        private val spots = HybridBinarizer(source)

        override fun getBlackRow(y: Int, row: BitArray?): BitArray = blackMatrix.getRow(y, row)

        override fun getBlackMatrix(): BitMatrix = spots.blackMatrix

        override fun createBinarizer(source: LuminanceSource): Binarizer = SpotBinarizer(source)
    }

    companion object {
        private val ANY_CODE = mapOf<DecodeHintType, Any>(DecodeHintType.TRY_HARDER to true)
        private val BAR_CODES = ANY_CODE + (
            DecodeHintType.POSSIBLE_FORMATS to listOf(
                BarcodeFormat.EAN_13,
                BarcodeFormat.UPC_A,
                BarcodeFormat.EAN_8,
                BarcodeFormat.UPC_E,
                BarcodeFormat.CODE_128,
                BarcodeFormat.CODE_39,
                BarcodeFormat.CODE_93,
                BarcodeFormat.ITF,
                BarcodeFormat.CODABAR,
            )
        )

        /**
         * A UPC-A code is an EAN-13 that starts with 0, and readers differ on
         * writing that 0: both spellings count, so a code saved by another
         * reader still ends its leg.
         */
        private fun texts(code: Result): List<String> = when {
            code.text.isNullOrEmpty() -> emptyList()
            code.barcodeFormat == BarcodeFormat.UPC_A -> listOf(code.text, "0${code.text}")
            else -> listOf(code.text)
        }

        /** The plane turned 90 degrees, its rows packed [height] bytes apart. */
        private fun quarterTurn(luma: ByteArray, stride: Int, width: Int, height: Int): ByteArray {
            val turned = ByteArray(width * height)
            for (y in 0 until height) {
                val column = height - 1 - y
                for (x in 0 until width) turned[x * height + column] = luma[y * stride + x]
            }
            return turned
        }
    }
}
