package com.deep.deeplens.deeplens_ai

import java.io.BufferedOutputStream
import java.io.OutputStream
import kotlin.math.cos
import kotlin.math.roundToInt

/**
 * Zero-dependency streaming Baseline JPEG encoder (ISO/IEC 10918-1, YCbCr 4:2:0).
 * Accepts 16 RGB scanlines at a time so even 16K (15360x8640) images encode with
 * minimal RAM (<24 MB) and open cleanly in every Android gallery and desktop viewer.
 */
class StreamingJpegEncoder(
    out: OutputStream,
    private val width: Int,
    private val height: Int,
    quality: Int = 92
) {
    private val bos = BufferedOutputStream(out, 65536)
    private var bitBuffer = 0
    private var bitCount = 0

    private val qY = IntArray(64)
    private val qC = IntArray(64)
    private val fdtY = FloatArray(64)
    private val fdtC = FloatArray(64)
    private val yBlock = FloatArray(64)
    private val cbBlock = FloatArray(64)
    private val crBlock = FloatArray(64)
    private val zzCoeff = IntArray(64)

    // Precomputed strip buffers for 16 scanlines
    private val stripY = FloatArray(width * 16)
    private val stripCb = FloatArray(width * 16)
    private val stripCr = FloatArray(width * 16)

    private var prevDcY = 0
    private var prevDcCb = 0
    private var prevDcCr = 0

    private val dcYCodes: IntArray
    private val dcYLens: IntArray
    private val acYCodes: IntArray
    private val acYLens: IntArray
    private val dcCCodes: IntArray
    private val dcCLens: IntArray
    private val acCCodes: IntArray
    private val acCLens: IntArray

    init {
        val q = quality.coerceIn(1, 100)
        val scale = if (q < 50) 5000 / q else 200 - q * 2

        for (i in 0 until 64) {
            val z = ZIGZAG[i]
            val yVal = ((STD_LUMA_Q[z] * scale + 50) / 100).coerceIn(1, 255)
            val cVal = ((STD_CHROMA_Q[z] * scale + 50) / 100).coerceIn(1, 255)
            qY[i] = yVal
            qC[i] = cVal
        }

        // Precompute AAN/DCT scaling factors folded with quantization tables
        for (row in 0 until 8) {
            for (col in 0 until 8) {
                val idx = row * 8 + col
                val s = AAN_SCALE[row] * AAN_SCALE[col]
                val qyOrig = ((STD_LUMA_Q[idx] * scale + 50) / 100).coerceIn(1, 255)
                val qcOrig = ((STD_CHROMA_Q[idx] * scale + 50) / 100).coerceIn(1, 255)
                fdtY[idx] = 1.0f / (qyOrig * s * 8.0f)
                fdtC[idx] = 1.0f / (qcOrig * s * 8.0f)
            }
        }

        val dcy = buildHuffTable(STD_DC_LUMA_BITS, STD_DC_LUMA_VALS, 12)
        dcYCodes = dcy.first
        dcYLens = dcy.second

        val acy = buildHuffTable(STD_AC_LUMA_BITS, STD_AC_LUMA_VALS, 256)
        acYCodes = acy.first
        acYLens = acy.second

        val dcc = buildHuffTable(STD_DC_CHROMA_BITS, STD_DC_CHROMA_VALS, 12)
        dcCCodes = dcc.first
        dcCLens = dcc.second

        val acc = buildHuffTable(STD_AC_CHROMA_BITS, STD_AC_CHROMA_VALS, 256)
        acCCodes = acc.first
        acCLens = acc.second

        writeHeaders()
    }

    private fun writeHeaders() {
        // SOI
        bos.write(0xFF); bos.write(0xD8)

        // APP0 JFIF
        bos.write(0xFF); bos.write(0xE0)
        writeShort(16)
        bos.write(byteArrayOf('J'.code.toByte(), 'F'.code.toByte(), 'I'.code.toByte(), 'F'.code.toByte(), 0))
        bos.write(1); bos.write(1) // version 1.1
        bos.write(0) // aspect units
        writeShort(1); writeShort(1)
        bos.write(0); bos.write(0)

        // DQT luminance (id 0)
        bos.write(0xFF); bos.write(0xDB)
        writeShort(67)
        bos.write(0)
        for (i in 0 until 64) bos.write(qY[i])

        // DQT chrominance (id 1)
        bos.write(0xFF); bos.write(0xDB)
        writeShort(67)
        bos.write(1)
        for (i in 0 until 64) bos.write(qC[i])

        // SOF0 Baseline DCT (YCbCr 4:2:0)
        bos.write(0xFF); bos.write(0xC0)
        writeShort(17)
        bos.write(8) // precision
        writeShort(height)
        writeShort(width)
        bos.write(3) // components
        // Y: 2x2 sampling, Q0
        bos.write(1); bos.write(0x22); bos.write(0)
        // Cb: 1x1 sampling, Q1
        bos.write(2); bos.write(0x11); bos.write(1)
        // Cr: 1x1 sampling, Q1
        bos.write(3); bos.write(0x11); bos.write(1)

        // DHT tables
        writeDht(0x00, STD_DC_LUMA_BITS, STD_DC_LUMA_VALS)
        writeDht(0x10, STD_AC_LUMA_BITS, STD_AC_LUMA_VALS)
        writeDht(0x01, STD_DC_CHROMA_BITS, STD_DC_CHROMA_VALS)
        writeDht(0x11, STD_AC_CHROMA_BITS, STD_AC_CHROMA_VALS)

        // SOS
        bos.write(0xFF); bos.write(0xDA)
        writeShort(12)
        bos.write(3)
        bos.write(1); bos.write(0x00)
        bos.write(2); bos.write(0x11)
        bos.write(3); bos.write(0x11)
        bos.write(0); bos.write(63); bos.write(0)
    }

    /**
     * Writes a strip of up to 16 rows in ARGB packed IntArray format.
     * [validRows] must be 16 for every strip except the final strip (1..16).
     */
    fun writeStrip(argbRows: IntArray, validRows: Int) {
        val lastRow = (validRows - 1).coerceAtLeast(0)
        // Convert RGB to level-shifted YCbCr (-128..127) and pad remaining rows by clamping
        for (y in 0 until 16) {
            val srcY = if (y < validRows) y else lastRow
            val srcOff = srcY * width
            val dstOff = y * width
            for (x in 0 until width) {
                val p = argbRows[srcOff + x]
                val r = (p ushr 16) and 0xFF
                val g = (p ushr 8) and 0xFF
                val b = p and 0xFF
                stripY[dstOff + x] = 0.299f * r + 0.587f * g + 0.114f * b - 128.0f
                stripCb[dstOff + x] = -0.168736f * r - 0.331264f * g + 0.5f * b
                stripCr[dstOff + x] = 0.5f * r - 0.418688f * g - 0.081312f * b
            }
        }

        val mcuCols = (width + 15) / 16
        for (mc in 0 until mcuCols) {
            val baseX = mc * 16

            // Four 8x8 Y blocks (top-left, top-right, bottom-left, bottom-right)
            for (by in 0 until 2) {
                for (bx in 0 until 2) {
                    val ox = baseX + bx * 8
                    val oy = by * 8
                    for (j in 0 until 8) {
                        val sy = oy + j
                        val rowOff = sy * width
                        val dst = j * 8
                        for (i in 0 until 8) {
                            val sx = (ox + i).coerceAtMost(width - 1)
                            yBlock[dst + i] = stripY[rowOff + sx]
                        }
                    }
                    prevDcY = encodeBlock(yBlock, fdtY, prevDcY, dcYCodes, dcYLens, acYCodes, acYLens)
                }
            }

            // 2x2 box-filtered 8x8 Cb and Cr blocks
            for (j in 0 until 8) {
                val sy0 = (j * 2) * width
                val sy1 = (j * 2 + 1) * width
                val dst = j * 8
                for (i in 0 until 8) {
                    val x0 = (baseX + i * 2).coerceAtMost(width - 1)
                    val x1 = (baseX + i * 2 + 1).coerceAtMost(width - 1)
                    cbBlock[dst + i] = 0.25f * (stripCb[sy0 + x0] + stripCb[sy0 + x1] + stripCb[sy1 + x0] + stripCb[sy1 + x1])
                    crBlock[dst + i] = 0.25f * (stripCr[sy0 + x0] + stripCr[sy0 + x1] + stripCr[sy1 + x0] + stripCr[sy1 + x1])
                }
            }

            prevDcCb = encodeBlock(cbBlock, fdtC, prevDcCb, dcCCodes, dcCLens, acCCodes, acCLens)
            prevDcCr = encodeBlock(crBlock, fdtC, prevDcCr, dcCCodes, dcCLens, acCCodes, acCLens)
        }
    }

    fun finish() {
        // Pad remaining bits in buffer with 1-bits
        if (bitCount > 0) {
            val padBits = 8 - bitCount
            writeBits((1 shl padBits) - 1, padBits)
        }
        // EOI
        bos.write(0xFF); bos.write(0xD9)
        bos.flush()
    }

    private fun encodeBlock(
        block: FloatArray,
        divisors: FloatArray,
        prevDc: Int,
        dcCodes: IntArray,
        dcLens: IntArray,
        acCodes: IntArray,
        acLens: IntArray
    ): Int {
        forwardDctAAN(block)

        // Quantize directly in zigzag order
        for (i in 0 until 64) {
            val z = ZIGZAG[i]
            zzCoeff[i] = (block[z] * divisors[z]).roundToInt()
        }

        // DC coefficient
        val dc = zzCoeff[0]
        val diff = dc - prevDc
        val dcCat = categoryOf(diff)
        writeBits(dcCodes[dcCat], dcLens[dcCat])
        if (dcCat > 0) {
            val bits = if (diff >= 0) diff else diff + ((1 shl dcCat) - 1)
            writeBits(bits, dcCat)
        }

        // AC coefficients
        var zeroRun = 0
        for (k in 1 until 64) {
            val v = zzCoeff[k]
            if (v == 0) {
                zeroRun++
            } else {
                while (zeroRun >= 16) {
                    writeBits(acCodes[0xF0], acLens[0xF0]) // ZRL
                    zeroRun -= 16
                }
                val cat = categoryOf(v)
                val sym = (zeroRun shl 4) or cat
                writeBits(acCodes[sym], acLens[sym])
                val bits = if (v >= 0) v else v + ((1 shl cat) - 1)
                writeBits(bits, cat)
                zeroRun = 0
            }
        }
        if (zeroRun > 0) {
            writeBits(acCodes[0x00], acLens[0x00]) // EOB
        }

        return dc
    }

    /**
     * In-place AAN (Arai, Agui, Nakajima) 2D 8x8 Forward DCT.
     * Very fast (only 5 multiplications per 1D transform).
     */
    private fun forwardDctAAN(d: FloatArray) {
        // Rows
        for (i in 0 until 8) {
            val o = i * 8
            val t0 = d[o + 0] + d[o + 7]
            val t7 = d[o + 0] - d[o + 7]
            val t1 = d[o + 1] + d[o + 6]
            val t6 = d[o + 1] - d[o + 6]
            val t2 = d[o + 2] + d[o + 5]
            val t5 = d[o + 2] - d[o + 5]
            val t3 = d[o + 3] + d[o + 4]
            val t4 = d[o + 3] - d[o + 4]

            val t10 = t0 + t3
            val t13 = t0 - t3
            val t11 = t1 + t2
            val t12 = t1 - t2

            d[o + 0] = t10 + t11
            d[o + 4] = t10 - t11

            val z1 = (t12 + t13) * 0.707106781f
            d[o + 2] = t13 + z1
            d[o + 6] = t13 - z1

            val tt10 = t4 + t5
            val tt11 = t5 + t6
            val tt12 = t6 + t7

            val z5 = (tt10 - tt12) * 0.382683433f
            val z2 = 0.541196100f * tt10 + z5
            val z4 = 1.306562965f * tt12 + z5
            val z3 = tt11 * 0.707106781f

            val z11 = t7 + z3
            val z13 = t7 - z3

            d[o + 5] = z13 + z2
            d[o + 3] = z13 - z2
            d[o + 1] = z11 + z4
            d[o + 7] = z11 - z4
        }

        // Columns
        for (i in 0 until 8) {
            val t0 = d[i + 0] + d[i + 56]
            val t7 = d[i + 0] - d[i + 56]
            val t1 = d[i + 8] + d[i + 48]
            val t6 = d[i + 8] - d[i + 48]
            val t2 = d[i + 16] + d[i + 40]
            val t5 = d[i + 16] - d[i + 40]
            val t3 = d[i + 24] + d[i + 32]
            val t4 = d[i + 24] - d[i + 32]

            val t10 = t0 + t3
            val t13 = t0 - t3
            val t11 = t1 + t2
            val t12 = t1 - t2

            d[i + 0] = t10 + t11
            d[i + 32] = t10 - t11

            val z1 = (t12 + t13) * 0.707106781f
            d[i + 16] = t13 + z1
            d[i + 48] = t13 - z1

            val tt10 = t4 + t5
            val tt11 = t5 + t6
            val tt12 = t6 + t7

            val z5 = (tt10 - tt12) * 0.382683433f
            val z2 = 0.541196100f * tt10 + z5
            val z4 = 1.306562965f * tt12 + z5
            val z3 = tt11 * 0.707106781f

            val z11 = t7 + z3
            val z13 = t7 - z3

            d[i + 40] = z13 + z2
            d[i + 24] = z13 - z2
            d[i + 8] = z11 + z4
            d[i + 56] = z11 - z4
        }
    }

    private fun categoryOf(v: Int): Int {
        var x = if (v < 0) -v else v
        var c = 0
        while (x > 0) {
            c++
            x = x ushr 1
        }
        return c
    }

    private fun writeBits(code: Int, length: Int) {
        bitBuffer = (bitBuffer shl length) or (code and ((1 shl length) - 1))
        bitCount += length
        while (bitCount >= 8) {
            bitCount -= 8
            val b = (bitBuffer ushr bitCount) and 0xFF
            bos.write(b)
            if (b == 0xFF) bos.write(0x00) // byte stuffing
        }
    }

    private fun writeShort(v: Int) {
        bos.write((v ushr 8) and 0xFF)
        bos.write(v and 0xFF)
    }

    private fun writeDht(htInfo: Int, bits: IntArray, vals: IntArray) {
        bos.write(0xFF); bos.write(0xC4)
        writeShort(2 + 1 + 16 + vals.size)
        bos.write(htInfo)
        for (i in 1..16) bos.write(bits[i])
        for (v in vals) bos.write(v)
    }

    private fun buildHuffTable(bits: IntArray, vals: IntArray, size: Int): Pair<IntArray, IntArray> {
        val codes = IntArray(size)
        val lens = IntArray(size)
        var code = 0
        var k = 0
        for (l in 1..16) {
            for (j in 0 until bits[l]) {
                val sym = vals[k++]
                codes[sym] = code
                lens[sym] = l
                code++
            }
            code = code shl 1
        }
        return codes to lens
    }

    companion object {
        private val AAN_SCALE = FloatArray(8) { i ->
            if (i == 0) 1.0f else cos(i * Math.PI / 16.0).toFloat() * 1.4142135623730951f
        }

        private val ZIGZAG = intArrayOf(
            0, 1, 8, 16, 9, 2, 3, 10,
            17, 24, 32, 25, 18, 11, 4, 5,
            12, 19, 26, 33, 40, 48, 41, 34,
            27, 20, 13, 6, 7, 14, 21, 28,
            35, 42, 49, 56, 57, 50, 43, 36,
            29, 22, 15, 23, 30, 37, 44, 51,
            58, 59, 52, 45, 38, 31, 39, 46,
            53, 60, 61, 54, 47, 55, 62, 63
        )

        private val STD_LUMA_Q = intArrayOf(
            16, 11, 10, 16, 24, 40, 51, 61,
            12, 12, 14, 19, 26, 58, 60, 55,
            14, 13, 16, 24, 40, 57, 69, 56,
            14, 17, 22, 29, 51, 87, 80, 62,
            18, 22, 37, 56, 68, 109, 103, 77,
            24, 35, 55, 64, 81, 104, 113, 92,
            49, 64, 78, 87, 103, 121, 120, 101,
            72, 92, 95, 98, 112, 100, 103, 99
        )

        private val STD_CHROMA_Q = intArrayOf(
            17, 18, 24, 47, 99, 99, 99, 99,
            18, 21, 26, 66, 99, 99, 99, 99,
            24, 26, 56, 99, 99, 99, 99, 99,
            47, 66, 99, 99, 99, 99, 99, 99,
            99, 99, 99, 99, 99, 99, 99, 99,
            99, 99, 99, 99, 99, 99, 99, 99,
            99, 99, 99, 99, 99, 99, 99, 99,
            99, 99, 99, 99, 99, 99, 99, 99
        )

        private val STD_DC_LUMA_BITS = intArrayOf(0, 0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0)
        private val STD_DC_LUMA_VALS = intArrayOf(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11)

        private val STD_DC_CHROMA_BITS = intArrayOf(0, 0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0)
        private val STD_DC_CHROMA_VALS = intArrayOf(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11)

        private val STD_AC_LUMA_BITS = intArrayOf(0, 0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d)
        private val STD_AC_LUMA_VALS = intArrayOf(
            0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12,
            0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07,
            0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08,
            0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0,
            0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0a, 0x16,
            0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28,
            0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39,
            0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49,
            0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59,
            0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
            0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79,
            0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
            0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98,
            0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7,
            0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6,
            0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5,
            0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4,
            0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2,
            0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea,
            0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
            0xf9, 0xfa
        )

        private val STD_AC_CHROMA_BITS = intArrayOf(0, 0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77)
        private val STD_AC_CHROMA_VALS = intArrayOf(
            0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21,
            0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71,
            0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91,
            0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0,
            0x15, 0x62, 0x72, 0xd1, 0x0a, 0x16, 0x24, 0x34,
            0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26,
            0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38,
            0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48,
            0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58,
            0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68,
            0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78,
            0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87,
            0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96,
            0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5,
            0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4,
            0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3,
            0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2,
            0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda,
            0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9,
            0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
            0xf9, 0xfa
        )
    }
}
