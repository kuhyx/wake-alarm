package com.kuhy.wake_alarm_sync

import com.google.zxing.BarcodeFormat
import com.google.zxing.MultiFormatWriter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class CodeReaderTest {
    /** A camera frame of one even [background], its rows padded the way a phone pads them. */
    private class Frame(
        val width: Int = 1920,
        val height: Int = 1080,
        val stride: Int = width + 64,
        background: Byte = GREY,
    ) {
        val luma = ByteArray(stride * height) { background }

        fun draw(
            text: String,
            format: BarcodeFormat,
            left: Int,
            top: Int,
            w: Int,
            h: Int,
            turns: Int = 0,
            paper: Byte = PAPER,
            ink: Byte = INK,
        ) = apply {
            val code = MultiFormatWriter().encode(text, format, w, h)
            repeat(turns) { code.rotate90() }
            for (y in 0 until code.height) {
                for (x in 0 until code.width) {
                    luma[(top + y) * stride + left + x] = if (code.get(x, y)) ink else paper
                }
            }
        }

        /** Smears each pixel over its neighbours in the row, as a lens does. */
        fun soften() = apply {
            for (y in 0 until height) {
                val row = luma.copyOfRange(y * stride, y * stride + width)
                for (x in 2 until width - 2) {
                    luma[y * stride + x] = (-2..2).sumOf { row[x + it].toInt() and 0xFF }.div(5).toByte()
                }
            }
        }

        fun read() = CodeReader().read(luma, stride, width, height)
    }

    private fun ean(turns: Int) =
        Frame().draw("5901234123457", BarcodeFormat.EAN_13, 500, 300, 400, 200, turns).read()

    @Test
    fun aQrCodeIsRead() {
        val frame = Frame().draw("desk", BarcodeFormat.QR_CODE, 700, 300, 300, 300)
        assertEquals(listOf("desk"), frame.read())
    }

    @Test
    fun aBarCodeIsReadHeldAnyWayUp() {
        for (turns in 0..3) assertEquals("$turns turns", listOf("5901234123457"), ean(turns))
    }

    /**
     * A white label on a grey table, as an emulator's camera showed it: one
     * brightness limit for the whole row falls between table and label, and the
     * lines break up. Each spot needs its own limit.
     */
    @Test
    fun aBarCodeIsReadOnAWideGreyTable() {
        for (turns in 0..3) {
            val frame = Frame(1280, 960, background = TABLE)
                .draw("5901234123457", BarcodeFormat.EAN_13, 100, 100, 700, 300, turns, WHITE, BLACK)
                .soften()
            assertEquals("$turns turns", listOf("5901234123457"), frame.read())
        }
    }

    @Test
    fun aUpcCodeCountsInBothSpellings() {
        val frame = Frame().draw("036000291452", BarcodeFormat.UPC_A, 500, 300, 400, 200)
        assertEquals(listOf("036000291452", "0036000291452"), frame.read())
    }

    @Test
    fun everyCodeOnThePackIsRead() {
        val frame = Frame()
            .draw("5901234123457", BarcodeFormat.EAN_13, 100, 300, 400, 200)
            .draw("https://example.com/a", BarcodeFormat.QR_CODE, 1200, 300, 400, 400)
        assertEquals(setOf("5901234123457", "https://example.com/a"), frame.read().toSet())
    }

    @Test
    fun anEmptyOrNoisyFrameHoldsNothing() {
        assertTrue(Frame().read().isEmpty())
        val noise = Frame()
        Random(1).nextBytes(noise.luma)
        assertTrue(noise.read().isEmpty())
    }

    private companion object {
        const val GREY = 170.toByte()
        const val INK = 30.toByte()
        const val PAPER = 225.toByte()
        const val TABLE = 138.toByte()
        const val BLACK = 16.toByte()
        const val WHITE = 235.toByte()
    }
}
