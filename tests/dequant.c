/* dequant.c: checks the dequantizer of src/decoder/mp3dec.c against
 * sign * x^(4/3) * 2^(e/4) * 2^FRAC in double precision, for every x of
 * the Huffman decoding, 0 to 8206, and the exponents of the scale
 * factors, small and large, on the host.
 *
 * It takes the decoder's own functions, by including its source: the
 * small path, dequant_small; the large one, dequant_big; and the left
 * shift of a large scale, L3_scale_up, each as L3_huffman uses it.
 */
#include <math.h>
#include <stdio.h>

#include "../src/decoder/mp3dec.c"

static int32_t ours(int x, int negative, int e)
{
    band_scale_t s = scale_of(e);
    static const uint8_t one_band[2] = { 1, 0 };
    int32_t v = x < 16 ? dequant_small(16 + x - 16 * negative, s.m, s.sh)
                       : dequant_big(x, negative, &s);
    L3_scale_up(&v, one_band, &s);
    return v;
}

int main(void)
{
    int e, x, neg, fails = 0;
    double worst = 0;
    long checked = 0;
    for (e = -300; e <= 80; e++) {
        for (x = 0; x <= 8206; x++) {
            for (neg = 0; neg <= 1; neg++) {
                double want = pow(x, 4.0 / 3) * pow(2, e / 4.0) * pow(2, FRAC);
                double got = ours(x, neg, e), tol, err;
                if (want > 2147483647.0)
                    want = 2147483647.0;
                if (neg)
                    want = -want;
                /* A step for each shift and product, and the linear
                 * interpolation of x^(4/3) above 256, 1.4e-5 at most. */
                tol = 3 + fabs(want) * 2e-5;
                err = fabs(got - want);
                if (err > tol) {
                    if (fails++ < 10)
                        printf("FAIL dequant x %d%s, e %d: %.0f, want %.0f\n",
                               x, neg ? " negative" : "", e, got, want);
                } else if (fabs(want) > 1e6 && err / fabs(want) > worst) {
                    worst = err / fabs(want);
                }
                checked++;
            }
        }
    }
    if (fails) {
        printf("FAIL dequant: %d of %ld values\n", fails, checked);
        return 1;
    }
    printf("PASS dequant: %ld values, the worst relative error above 1e6 %.1e\n", checked, worst);
    return 0;
}
