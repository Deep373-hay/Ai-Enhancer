package com.ai.enhancer

import android.graphics.Bitmap
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.opengl.GLUtils
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.max
import kotlin.math.min

/**
 * Fast Mode 2-Pass GPU Super-Resolution Shader (OpenGL ES 2.0 FBO).
 *
 * Pass 1: 16-tap Catmull-Rom bicubic interpolation + edge-preserving de-blocking FBO.
 * Pass 2: Anime4K-style Sobel gradient edge/line reconstruction + luma-only CAS detail boost.
 *
 * Uses BT.709 luminance weights (0.2126, 0.7152, 0.0722) throughout.
 */
object GpuSuperResShader {

    /**
     * Offscreen 2-pass GPU upscaling for Bitmap (used by Fast Mode photo enhance
     * and video frame preview fallback). Safe fallback to original Bitmap if EGL unavailable.
     */
    fun upscaleBitmap(
        src: Bitmap,
        dstW: Int,
        dstH: Int,
        sharpStrength: Float = 0.55f,
        deblockStrength: Float = 0.35f,
        lineStrength: Float = 0.45f
    ): Bitmap {
        val outW = dstW.coerceIn(16, 4096)
        val outH = dstH.coerceIn(16, 4096)
        var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
        var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
        var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
        val texIds = IntArray(2)
        val fboIds = IntArray(1)
        var prog1 = 0
        var prog2 = 0

        return try {
            eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            val vers = IntArray(2)
            if (!EGL14.eglInitialize(eglDisplay, vers, 0, vers, 1)) {
                return Bitmap.createScaledBitmap(src, outW, outH, true)
            }
            val attribs = intArrayOf(
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                EGL14.EGL_RED_SIZE, 8,
                EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8,
                EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_NONE
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val num = IntArray(1)
            EGL14.eglChooseConfig(eglDisplay, attribs, 0, configs, 0, 1, num, 0)
            val cfg = configs[0] ?: return Bitmap.createScaledBitmap(src, outW, outH, true)

            eglContext = EGL14.eglCreateContext(
                eglDisplay, cfg, EGL14.EGL_NO_CONTEXT,
                intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0
            )
            eglSurface = EGL14.eglCreatePbufferSurface(
                eglDisplay, cfg,
                intArrayOf(EGL14.EGL_WIDTH, outW, EGL14.EGL_HEIGHT, outH, EGL14.EGL_NONE), 0
            )
            EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)

            // Upload source bitmap into texIds[0]
            GLES20.glGenTextures(2, texIds, 0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texIds[0])
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
            GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, src, 0)

            // Intermediate FBO texture texIds[1] at target size
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texIds[1])
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
            GLES20.glTexImage2D(
                GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, outW, outH, 0,
                GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null
            )

            GLES20.glGenFramebuffers(1, fboIds, 0)
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fboIds[0])
            GLES20.glFramebufferTexture2D(
                GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0,
                GLES20.GL_TEXTURE_2D, texIds[1], 0
            )

            val quad = makeFloatBuffer(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f))
            val uvsPass1 = makeFloatBuffer(floatArrayOf(0f, 1f, 1f, 1f, 0f, 0f, 1f, 0f))
            val uvsPass2 = makeFloatBuffer(floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f))

            // Pass 1: 16-tap Catmull-Rom bicubic + edge-preserving de-blocking -> FBO
            prog1 = buildProgram(VERTEX_PASSTHROUGH, PASS1_CATMULL_DEBLOCK_2D)
            GLES20.glViewport(0, 0, outW, outH)
            GLES20.glUseProgram(prog1)
            bindQuad(prog1, quad, uvsPass1)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texIds[0])
            GLES20.glUniform1i(GLES20.glGetUniformLocation(prog1, "uTex"), 0)
            GLES20.glUniform2f(GLES20.glGetUniformLocation(prog1, "uSrcSize"), src.width.toFloat(), src.height.toFloat())
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog1, "uDeblock"), deblockStrength.coerceIn(0f, 1f))
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)

            // Pass 2: Anime4K-style gradient edge reconstruction + luma-only CAS -> pbuffer
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            prog2 = buildProgram(VERTEX_PASSTHROUGH, PASS2_ANIME4K_CAS_2D)
            GLES20.glViewport(0, 0, outW, outH)
            GLES20.glUseProgram(prog2)
            bindQuad(prog2, quad, uvsPass2)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texIds[1])
            GLES20.glUniform1i(GLES20.glGetUniformLocation(prog2, "uTex"), 0)
            GLES20.glUniform2f(GLES20.glGetUniformLocation(prog2, "uTexel"), 1f / outW.toFloat(), 1f / outH.toFloat())
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uSharp"), sharpStrength.coerceIn(0f, 1.2f))
            GLES20.glUniform1f(GLES20.glGetUniformLocation(prog2, "uLine"), lineStrength.coerceIn(0f, 1.0f))
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GLES20.glFinish()

            val pixelBuf = ByteBuffer.allocateDirect(outW * outH * 4).order(ByteOrder.nativeOrder())
            GLES20.glReadPixels(0, 0, outW, outH, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixelBuf)
            pixelBuf.rewind()
            val outBmp = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
            outBmp.copyPixelsFromBuffer(pixelBuf)
            outBmp
        } catch (_: Throwable) {
            Bitmap.createScaledBitmap(src, outW, outH, true)
        } finally {
            try { if (prog1 != 0) GLES20.glDeleteProgram(prog1) } catch (_: Exception) {}
            try { if (prog2 != 0) GLES20.glDeleteProgram(prog2) } catch (_: Exception) {}
            try { GLES20.glDeleteFramebuffers(1, fboIds, 0) } catch (_: Exception) {}
            try { GLES20.glDeleteTextures(2, texIds, 0) } catch (_: Exception) {}
            try { if (eglDisplay !== EGL14.EGL_NO_DISPLAY) EGL14.eglDestroySurface(eglDisplay, eglSurface) } catch (_: Exception) {}
            try { if (eglDisplay !== EGL14.EGL_NO_DISPLAY) EGL14.eglDestroyContext(eglDisplay, eglContext) } catch (_: Exception) {}
            try { if (eglDisplay !== EGL14.EGL_NO_DISPLAY) EGL14.eglTerminate(eglDisplay) } catch (_: Exception) {}
        }
    }

    internal fun buildProgram(vs: String, fs: String): Int {
        val v = compileShader(GLES20.GL_VERTEX_SHADER, vs)
        val f = compileShader(GLES20.GL_FRAGMENT_SHADER, fs)
        val p = GLES20.glCreateProgram()
        GLES20.glAttachShader(p, v)
        GLES20.glAttachShader(p, f)
        GLES20.glLinkProgram(p)
        GLES20.glDeleteShader(v)
        GLES20.glDeleteShader(f)
        return p
    }

    private fun compileShader(type: Int, src: String): Int {
        val s = GLES20.glCreateShader(type)
        GLES20.glShaderSource(s, src)
        GLES20.glCompileShader(s)
        return s
    }

    private fun bindQuad(prog: Int, quad: FloatBuffer, uvs: FloatBuffer) {
        val aPos = GLES20.glGetAttribLocation(prog, "aPosition")
        val aTex = GLES20.glGetAttribLocation(prog, "aTextureCoord")
        GLES20.glEnableVertexAttribArray(aPos)
        GLES20.glVertexAttribPointer(aPos, 2, GLES20.GL_FLOAT, false, 0, quad)
        GLES20.glEnableVertexAttribArray(aTex)
        GLES20.glVertexAttribPointer(aTex, 2, GLES20.GL_FLOAT, false, 0, uvs)
    }

    internal fun makeFloatBuffer(arr: FloatArray): FloatBuffer =
        ByteBuffer.allocateDirect(arr.size * 4)
            .order(ByteOrder.nativeOrder())
            .asFloatBuffer()
            .apply { put(arr); position(0) }

    const val VERTEX_PASSTHROUGH = """
        attribute vec4 aPosition;
        attribute vec4 aTextureCoord;
        varying vec2 vTexCoord;
        void main() {
            gl_Position = aPosition;
            vTexCoord = aTextureCoord.xy;
        }
    """

    const val VERTEX_OES_MVP = """
        uniform mat4 uMVPMatrix;
        uniform mat4 uSTMatrix;
        attribute vec4 aPosition;
        attribute vec4 aTextureCoord;
        varying vec2 vTexCoord;
        varying vec2 vRawCoord;
        void main() {
            gl_Position = uMVPMatrix * aPosition;
            vTexCoord = (uSTMatrix * aTextureCoord).xy;
            vRawCoord = aTextureCoord.xy;
        }
    """

    private const val CATMULL_DEBLOCK_BODY = """
        vec4 cubicWeights(float f) {
            float f2 = f * f;
            float f3 = f2 * f;
            return vec4(
                -0.5 * f + f2 - 0.5 * f3,
                 1.0 - 2.5 * f2 + 1.5 * f3,
                 0.5 * f + 2.0 * f2 - 1.5 * f3,
                -0.5 * f2 + 0.5 * f3
            );
        }

        float luma709(vec3 c) {
            return dot(c, vec3(0.2126, 0.7152, 0.0722));
        }

        vec3 sampleCatmull16(vec2 uv, vec2 srcSize) {
            vec2 texel = 1.0 / srcSize;
            vec2 p = uv * srcSize - 0.5;
            vec2 f = fract(p);
            vec2 base = (floor(p) + 0.5) * texel;
            vec4 wx = cubicWeights(f.x);
            vec4 wy = cubicWeights(f.y);
            vec3 acc = vec3(0.0);
            for (int j = -1; j <= 2; j++) {
                float wY = (j == -1) ? wy.x : ((j == 0) ? wy.y : ((j == 1) ? wy.z : wy.w));
                vec3 row = vec3(0.0);
                for (int i = -1; i <= 2; i++) {
                    float wX = (i == -1) ? wx.x : ((i == 0) ? wx.y : ((i == 1) ? wx.z : wx.w));
                    vec2 coord = clamp(base + vec2(float(i), float(j)) * texel, vec2(0.0), vec2(1.0));
                    row += sampleSrc(coord) * wX;
                }
                acc += row * wY;
            }
            return clamp(acc, 0.0, 1.0);
        }

        vec3 edgePreservingDeblock(vec2 uv, vec2 srcSize, vec3 center, float strength) {
            if (strength <= 0.01) return center;
            vec2 t = 1.0 / srcSize;
            vec3 n = sampleSrc(clamp(uv + vec2(0.0, -t.y), 0.0, 1.0));
            vec3 s = sampleSrc(clamp(uv + vec2(0.0,  t.y), 0.0, 1.0));
            vec3 l = sampleSrc(clamp(uv + vec2(-t.x, 0.0), 0.0, 1.0));
            vec3 r = sampleSrc(clamp(uv + vec2( t.x, 0.0), 0.0, 1.0));
            float lc = luma709(center);
            float wn = exp(-abs(luma709(n) - lc) * 18.0);
            float ws = exp(-abs(luma709(s) - lc) * 18.0);
            float wl = exp(-abs(luma709(l) - lc) * 18.0);
            float wr = exp(-abs(luma709(r) - lc) * 18.0);
            vec3 avg = (center + n * wn + s * ws + l * wl + r * wr) / (1.0 + wn + ws + wl + wr);
            return mix(center, avg, strength * 0.48);
        }
    """

    const val PASS1_CATMULL_DEBLOCK_2D = """
        precision mediump float;
        varying vec2 vTexCoord;
        uniform sampler2D uTex;
        uniform vec2 uSrcSize;
        uniform float uDeblock;
        vec3 sampleSrc(vec2 uv) { return texture2D(uTex, uv).rgb; }
    """ + CATMULL_DEBLOCK_BODY + """
        void main() {
            vec3 cr = sampleCatmull16(vTexCoord, uSrcSize);
            vec3 clean = edgePreservingDeblock(vTexCoord, uSrcSize, cr, uDeblock);
            gl_FragColor = vec4(clean, 1.0);
        }
    """

    const val PASS1_CATMULL_DEBLOCK_OES = """
        #extension GL_OES_EGL_image_external : require
        precision mediump float;
        varying vec2 vTexCoord;
        uniform samplerExternalOES sTexture;
        uniform vec2 uSrcSize;
        uniform float uDeblock;
        vec3 sampleSrc(vec2 uv) { return texture2D(sTexture, uv).rgb; }
    """ + CATMULL_DEBLOCK_BODY + """
        void main() {
            vec3 cr = sampleCatmull16(vTexCoord, uSrcSize);
            vec3 clean = edgePreservingDeblock(vTexCoord, uSrcSize, cr, uDeblock);
            gl_FragColor = vec4(clean, 1.0);
        }
    """

    /**
     * Pass 2 fragment shader: Anime4K-style Sobel gradient edge/line reconstruction
     * + luma-only Contrast Adaptive Sharpening (CAS) using BT.709 luminance.
     */
    const val PASS2_ANIME4K_CAS_2D = """
        precision mediump float;
        varying vec2 vTexCoord;
        uniform sampler2D uTex;
        uniform vec2 uTexel;
        uniform float uSharp;
        uniform float uLine;

        float luma709(vec3 c) {
            return dot(c, vec3(0.2126, 0.7152, 0.0722));
        }

        void main() {
            vec3 c  = texture2D(uTex, vTexCoord).rgb;
            vec3 n  = texture2D(uTex, clamp(vTexCoord + vec2(0.0, -uTexel.y), 0.0, 1.0)).rgb;
            vec3 s  = texture2D(uTex, clamp(vTexCoord + vec2(0.0,  uTexel.y), 0.0, 1.0)).rgb;
            vec3 l  = texture2D(uTex, clamp(vTexCoord + vec2(-uTexel.x, 0.0), 0.0, 1.0)).rgb;
            vec3 r  = texture2D(uTex, clamp(vTexCoord + vec2( uTexel.x, 0.0), 0.0, 1.0)).rgb;
            vec3 nw = texture2D(uTex, clamp(vTexCoord + vec2(-uTexel.x, -uTexel.y), 0.0, 1.0)).rgb;
            vec3 ne = texture2D(uTex, clamp(vTexCoord + vec2( uTexel.x, -uTexel.y), 0.0, 1.0)).rgb;
            vec3 sw = texture2D(uTex, clamp(vTexCoord + vec2(-uTexel.x,  uTexel.y), 0.0, 1.0)).rgb;
            vec3 se = texture2D(uTex, clamp(vTexCoord + vec2( uTexel.x,  uTexel.y), 0.0, 1.0)).rgb;

            float lc = luma709(c);
            float ln = luma709(n); float ls = luma709(s);
            float ll = luma709(l); float lr = luma709(r);
            float lnw = luma709(nw); float lne = luma709(ne);
            float lsw = luma709(sw); float lse = luma709(se);

            // Anime4K-style Sobel gradient line reconstruction
            float gx = (lne + 2.0 * lr + lse) - (lnw + 2.0 * ll + lsw);
            float gy = (lsw + 2.0 * ls + lse) - (lnw + 2.0 * ln + lne);
            float grad = sqrt(gx * gx + gy * gy);
            vec2 dir = grad > 0.004 ? normalize(vec2(gx, gy)) : vec2(0.0);
            vec3 alongA = texture2D(uTex, clamp(vTexCoord + dir * uTexel, 0.0, 1.0)).rgb;
            vec3 alongB = texture2D(uTex, clamp(vTexCoord - dir * uTexel, 0.0, 1.0)).rgb;
            float darkPush = clamp(grad * uLine * 1.4, 0.0, 0.45);
            vec3 edgeRef = (luma709(alongA) < luma709(alongB)) ? alongA : alongB;
            vec3 recon = mix(c, edgeRef, darkPush * (luma709(edgeRef) < lc ? 1.0 : 0.25));

            // Luma-only Contrast Adaptive Sharpening (CAS) — zero color haloing
            float mn = min(lc, min(min(ln, ls), min(ll, lr)));
            float mx = max(lc, max(max(ln, ls), max(ll, lr)));
            float amp = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, 0.001), 0.0, 1.0));
            float casWeight = -amp * mix(0.0, 0.24, clamp(uSharp, 0.0, 1.2));
            float newLuma = (lc + (ln + ls + ll + lr) * casWeight) / (1.0 + 4.0 * casWeight);
            float deltaL = clamp(newLuma - lc, -0.18, 0.18);
            vec3 outCol = clamp(recon + vec3(deltaL), 0.0, 1.0);
            gl_FragColor = vec4(outCol, 1.0);
        }
    """

    const val PASS2_ANIME4K_CAS_GRADE_2D = """
        precision mediump float;
        varying vec2 vTexCoord;
        uniform sampler2D uTex;
        uniform vec2 uTexel;
        uniform float uSharp;
        uniform float uLine;
        uniform float uExposure;
        uniform float uBrightness;
        uniform float uContrast;
        uniform float uSaturation;
        uniform float uWarmth;
        uniform float uTint;
        uniform float uVignette;
        uniform float uFade;
        uniform float uSepia;
        uniform float uGray;

        float luma709(vec3 c) {
            return dot(c, vec3(0.2126, 0.7152, 0.0722));
        }

        void main() {
            vec3 c  = texture2D(uTex, vTexCoord).rgb;
            vec3 n  = texture2D(uTex, clamp(vTexCoord + vec2(0.0, -uTexel.y), 0.0, 1.0)).rgb;
            vec3 s  = texture2D(uTex, clamp(vTexCoord + vec2(0.0,  uTexel.y), 0.0, 1.0)).rgb;
            vec3 l  = texture2D(uTex, clamp(vTexCoord + vec2(-uTexel.x, 0.0), 0.0, 1.0)).rgb;
            vec3 r  = texture2D(uTex, clamp(vTexCoord + vec2( uTexel.x, 0.0), 0.0, 1.0)).rgb;
            vec3 nw = texture2D(uTex, clamp(vTexCoord + vec2(-uTexel.x, -uTexel.y), 0.0, 1.0)).rgb;
            vec3 ne = texture2D(uTex, clamp(vTexCoord + vec2( uTexel.x, -uTexel.y), 0.0, 1.0)).rgb;
            vec3 sw = texture2D(uTex, clamp(vTexCoord + vec2(-uTexel.x,  uTexel.y), 0.0, 1.0)).rgb;
            vec3 se = texture2D(uTex, clamp(vTexCoord + vec2( uTexel.x,  uTexel.y), 0.0, 1.0)).rgb;

            float lc = luma709(c);
            float ln = luma709(n); float ls = luma709(s);
            float ll = luma709(l); float lr = luma709(r);
            float lnw = luma709(nw); float lne = luma709(ne);
            float lsw = luma709(sw); float lse = luma709(se);

            float gx = (lne + 2.0 * lr + lse) - (lnw + 2.0 * ll + lsw);
            float gy = (lsw + 2.0 * ls + lse) - (lnw + 2.0 * ln + lne);
            float grad = sqrt(gx * gx + gy * gy);
            vec2 dir = grad > 0.004 ? normalize(vec2(gx, gy)) : vec2(0.0);
            vec3 alongA = texture2D(uTex, clamp(vTexCoord + dir * uTexel, 0.0, 1.0)).rgb;
            vec3 alongB = texture2D(uTex, clamp(vTexCoord - dir * uTexel, 0.0, 1.0)).rgb;
            float darkPush = clamp(grad * uLine * 1.4, 0.0, 0.45);
            vec3 edgeRef = (luma709(alongA) < luma709(alongB)) ? alongA : alongB;
            vec3 recon = mix(c, edgeRef, darkPush * (luma709(edgeRef) < lc ? 1.0 : 0.25));

            float mn = min(lc, min(min(ln, ls), min(ll, lr)));
            float mx = max(lc, max(max(ln, ls), max(ll, lr)));
            float amp = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, 0.001), 0.0, 1.0));
            float casWeight = -amp * mix(0.0, 0.24, clamp(uSharp, 0.0, 1.2));
            float newLuma = (lc + (ln + ls + ll + lr) * casWeight) / (1.0 + 4.0 * casWeight);
            vec3 col = clamp(recon + vec3(clamp(newLuma - lc, -0.18, 0.18)), 0.0, 1.0);

            // Strict Color Lock: leave RGB colors completely untouched unless sliders are non-zero
            float anyGrade = abs(uExposure) + abs(uBrightness) + abs(uContrast) + abs(uSaturation) + abs(uWarmth) + abs(uTint) + uSepia + uFade + uGray + uVignette;
            if (anyGrade > 0.005) {
                col = col * pow(2.0, uExposure * 1.5) + vec3(uBrightness * 0.35);
                col.r += uWarmth * 0.16 + uTint * 0.04;
                col.g -= uTint * 0.10;
                col.b -= uWarmth * 0.16 - uTint * 0.04;
                col = (col - 0.5) * (1.0 + uContrast * 0.9) + 0.5;
                float lum = luma709(col);
                float sat = uGray > 0.5 ? 0.0 : (1.0 + uSaturation);
                col = mix(vec3(lum), col, sat);
                if (uSepia > 0.01) {
                    vec3 sep = vec3(
                        dot(col, vec3(0.393, 0.769, 0.189)),
                        dot(col, vec3(0.349, 0.686, 0.168)),
                        dot(col, vec3(0.272, 0.534, 0.131))
                    );
                    col = mix(col, sep, clamp(uSepia, 0.0, 1.0));
                }
                if (uFade > 0.01) {
                    float lift = uFade * 0.18;
                    col = col * (1.0 - lift) + vec3(lift);
                }
                if (uVignette > 0.01) {
                    vec2 d = vTexCoord - 0.5;
                    float vig = 1.0 - uVignette * 1.2 * dot(d, d);
                    col *= clamp(vig, 0.2, 1.0);
                }
            }
            gl_FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
        }
    """
}
