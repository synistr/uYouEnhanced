// Podcast mode's voice filter, in plain C so it can be tested outside the app.
//
// Close microphones make the lowest part of a voice (its pitch and chest resonance, about 70 to 350 Hz) swell on
// some syllables, which earbuds turn into a vibration. A fixed bass cut would thin out the whole voice, so this
// mostly holds back the swells: two bands are compared with the rest of the same voice and only turned down while
// they stick out. On top come a rumble filter and a small bass trim. It never boosts, adds no delay, and leaves
// everything above about 800 Hz alone.

#pragma once

#include <math.h>
#include <stdbool.h>
#include <string.h>

#define UYT_VOICE_MAX_CHANNELS 2
#define UYT_VOICE_BLOCK 16 // frames between gain updates, about 0.3 ms

typedef struct {
    float rumbleHz;    // high-pass
    float trim;        // dB, constant bass shelf
    float boomLimit;   // dB relative to the rest of the voice, around 110 Hz
    float boomRange;   // dB, the most it may be turned down
    float chestLimit;  // the same around 240 Hz
    float chestRange;
} UYTVoicePreset;

// Off, light, medium, strong
static const UYTVoicePreset UYTVoicePresets[4] = {
    {60, 0, 0, 0, 0, 0},
    {60, -1, -5, 8, 0, 6},
    {70, -2, -8, 12, -3, 9},
    {80, -4, -11, 15, -6, 12},
};

// Zavalishin/Simper state variable filter: gives the band and the lows of a signal, stays stable while it is retuned.
typedef struct { float k, a1, a2, a3; } UYTVoiceTuning;
typedef struct { float s1, s2; } UYTVoiceState;
typedef struct { float band, low; } UYTVoiceSplit;

typedef struct {
    float now, step; // moves a little every sample
    float dB;
} UYTVoiceGain;

typedef struct {
    float sampleRate;
    int channels;
    int level;             // what is playing now, also while it fades out
    int blockPosition;
    UYTVoiceGain amount;   // 0 = untouched, 1 = filtered
    UYTVoiceGain trim, boom, chest;
    float boomSum, chestSum, bodySum;
    float boomPower, chestPower, bodyPower;
    float rumbleG, trimA;
    float fade, attack, release, bodySmoothing, gainSmoothing, slowSmoothing;
    UYTVoiceTuning rumbleTuning, boomTuning, chestTuning;
    UYTVoiceTuning hear70, hear170, hear350, hear3500;
    UYTVoiceState hear[6];
    UYTVoiceState voice[UYT_VOICE_MAX_CHANNELS][4];
} UYTVoiceFilter;

static inline UYTVoiceSplit UYTVoiceTick(const UYTVoiceTuning *t, UYTVoiceState *s, float x) {
    float v3 = x - s->s2;
    UYTVoiceSplit v;
    v.band = t->a1 * s->s1 + t->a2 * v3;
    v.low = s->s2 + t->a2 * s->s1 + t->a3 * v3;
    s->s1 = 2 * v.band - s->s1;
    s->s2 = 2 * v.low - s->s2;
    return v;
}

static inline float UYTVoiceLow(const UYTVoiceTuning *t, UYTVoiceState *s, float x) {
    return UYTVoiceTick(t, s, x).low;
}

static inline float UYTVoiceHigh(const UYTVoiceTuning *t, UYTVoiceState *s, float x) {
    UYTVoiceSplit v = UYTVoiceTick(t, s, x);
    return x - t->k * v.band - v.low;
}

static inline UYTVoiceTuning UYTVoiceTune(float g, float q) {
    UYTVoiceTuning t;
    t.k = 1 / q;
    t.a1 = 1 / (1 + g * (g + t.k));
    t.a2 = g * t.a1;
    t.a3 = g * t.a2;
    return t;
}

static inline float UYTVoiceG(const UYTVoiceFilter *f, float hz) {
    return tanf((float)M_PI * hz / f->sampleRate);
}

// Per-block smoothing for a time constant in seconds
static inline float UYTVoiceSmoothing(const UYTVoiceFilter *f, float seconds) {
    return 1 - expf(-UYT_VOICE_BLOCK / (seconds * f->sampleRate));
}

static inline void UYTVoiceGlide(UYTVoiceGain *gain, float target) {
    gain->step = (target - gain->now) / UYT_VOICE_BLOCK;
}

static inline void UYTVoiceGlideDB(UYTVoiceGain *gain, float targetDB, float smoothing) {
    gain->dB += smoothing * (targetDB - gain->dB);
    UYTVoiceGlide(gain, powf(10, gain->dB / 20));
}

// Forgets the audio so far (after seeking), but keeps the setting.
static inline void UYTVoiceReset(UYTVoiceFilter *f) {
    memset(f->hear, 0, sizeof(f->hear));
    memset(f->voice, 0, sizeof(f->voice));
    f->boomSum = f->chestSum = f->bodySum = 0;
    f->boomPower = f->chestPower = f->bodyPower = 0;
    f->blockPosition = 0;
    f->boom.now = f->chest.now = 1;
    f->boom.dB = f->chest.dB = 0;
    f->trim.dB = UYTVoicePresets[f->level].trim;
    f->trim.now = powf(10, f->trim.dB / 20);
    f->boom.step = f->chest.step = f->trim.step = f->amount.step = 0;
    if (f->sampleRate <= 0) return;
    f->rumbleG = UYTVoiceG(f, UYTVoicePresets[f->level].rumbleHz);
    f->rumbleTuning = UYTVoiceTune(f->rumbleG, 0.707f);
}

// Returns false for formats it doesn't handle (surround, very low sample rates). Those play untouched.
static inline bool UYTVoiceConfigure(UYTVoiceFilter *f, double sampleRate, unsigned channels) {
    memset(f, 0, sizeof(*f));
    if (channels < 1 || channels > UYT_VOICE_MAX_CHANNELS || !(sampleRate >= 16000 && sampleRate <= 192000)) return false;
    f->sampleRate = (float)sampleRate;
    f->channels = (int)channels;
    f->fade = UYTVoiceSmoothing(f, 0.03f);
    f->attack = UYTVoiceSmoothing(f, 0.006f);
    f->release = UYTVoiceSmoothing(f, 0.06f);
    f->bodySmoothing = UYTVoiceSmoothing(f, 0.4f);
    f->gainSmoothing = UYTVoiceSmoothing(f, 0.004f);
    f->slowSmoothing = UYTVoiceSmoothing(f, 0.05f);
    float trimG = UYTVoiceG(f, 200);
    f->trimA = trimG / (1 + trimG);
    f->boomTuning = UYTVoiceTune(UYTVoiceG(f, 110), 0.8f);
    f->chestTuning = UYTVoiceTune(UYTVoiceG(f, 240), 0.9f);
    f->hear70 = UYTVoiceTune(UYTVoiceG(f, 70), 0.707f);
    f->hear170 = UYTVoiceTune(UYTVoiceG(f, 170), 0.707f);
    f->hear350 = UYTVoiceTune(UYTVoiceG(f, 350), 0.707f);
    f->hear3500 = UYTVoiceTune(UYTVoiceG(f, 3500), 0.707f);
    UYTVoiceReset(f);
    return true;
}

// Starts fully on instead of fading in, so a video doesn't begin with a moment of the untouched voice.
static inline void UYTVoiceStart(UYTVoiceFilter *f, int level) {
    if (level < 1 || level > 3) return;
    f->level = level;
    UYTVoiceReset(f);
    f->amount.now = 1;
}

static inline float UYTVoiceCut(float band, float body, float limit, float range) {
    float over = 10 * log10f((band + 1e-12f) / (body + 1e-12f)) - limit;
    if (over <= 0) return 0;
    // Nearly everything that sticks out, easing in over the first few dB
    float cut = over < 4 ? over * over / 8 : over - 2;
    cut *= 0.9f;
    return cut > range ? -range : -cut;
}

static inline void UYTVoiceEndBlock(UYTVoiceFilter *f, bool on) {
    const UYTVoicePreset *p = &UYTVoicePresets[f->level];
    float boom = f->boomSum / UYT_VOICE_BLOCK, chest = f->chestSum / UYT_VOICE_BLOCK, body = f->bodySum / UYT_VOICE_BLOCK;
    f->boomSum = f->chestSum = f->bodySum = 0;
    f->boomPower += (boom > f->boomPower ? f->attack : f->release) * (boom - f->boomPower);
    f->chestPower += (chest > f->chestPower ? f->attack : f->release) * (chest - f->chestPower);
    // The voice's own level, held through pauses so the next word starts with a sensible comparison
    if (body > 1e-7f) f->bodyPower += (f->bodyPower == 0 ? 1 : f->bodySmoothing) * (body - f->bodyPower);

    float boomCut = 0, chestCut = 0;
    if (f->bodyPower > 0) {
        boomCut = UYTVoiceCut(f->boomPower, f->bodyPower, p->boomLimit, p->boomRange);
        chestCut = UYTVoiceCut(f->chestPower, f->bodyPower, p->chestLimit, p->chestRange);
    }
    UYTVoiceGlideDB(&f->boom, boomCut, f->gainSmoothing);
    UYTVoiceGlideDB(&f->chest, chestCut, f->gainSmoothing);
    UYTVoiceGlideDB(&f->trim, p->trim, f->slowSmoothing);

    float amount = f->amount.now + f->fade * ((on ? 1 : 0) - f->amount.now);
    if (fabsf((on ? 1 : 0) - f->amount.now) < 0.0005f) amount = on ? 1 : 0;
    UYTVoiceGlide(&f->amount, amount);
    f->amount.dB = amount; // where this block ends, to land there exactly

    float rumbleG = UYTVoiceG(f, p->rumbleHz);
    if (f->rumbleG != rumbleG) {
        f->rumbleG += f->slowSmoothing * (rumbleG - f->rumbleG);
        if (fabsf(rumbleG - f->rumbleG) < rumbleG * 0.001f) f->rumbleG = rumbleG;
        f->rumbleTuning = UYTVoiceTune(f->rumbleG, 0.707f);
    }
}

// Filters interleaved samples in place. Level 0 fades out and then leaves the samples exactly as they are.
static inline void UYTVoiceProcess(UYTVoiceFilter *f, float *samples, long frames, int level) {
    if (f->sampleRate <= 0 || frames <= 0) return;
    if (level < 0 || level > 3) level = 0;
    if (level == 0 && f->amount.now == 0 && f->amount.step == 0) return;
    if (level != 0 && level != f->level) {
        bool resting = f->amount.now == 0;
        f->level = level;
        if (resting) UYTVoiceReset(f);
    }

    for (long i = 0; i < frames; i++) {
        float *frame = samples + i * f->channels;
        float mid = f->channels == 2 ? 0.5f * (frame[0] + frame[1]) : frame[0];
        float boom = UYTVoiceLow(&f->hear170, &f->hear[1], UYTVoiceHigh(&f->hear70, &f->hear[0], mid));
        float chest = UYTVoiceLow(&f->hear350, &f->hear[3], UYTVoiceHigh(&f->hear170, &f->hear[2], mid));
        float body = UYTVoiceLow(&f->hear3500, &f->hear[5], UYTVoiceHigh(&f->hear350, &f->hear[4], mid));
        f->boomSum += boom * boom;
        f->chestSum += chest * chest;
        f->bodySum += body * body;

        f->boom.now += f->boom.step;
        f->chest.now += f->chest.step;
        f->trim.now += f->trim.step;
        f->amount.now += f->amount.step;

        for (int c = 0; c < f->channels; c++) {
            UYTVoiceState *s = f->voice[c];
            float x = frame[c];
            float y = UYTVoiceHigh(&f->rumbleTuning, &s[0], x);
            float v = f->trimA * (y - s[1].s1), low = v + s[1].s1; // first-order low-pass
            s[1].s1 = low + v;
            y += (f->trim.now - 1) * low;
            y += (f->boom.now - 1) * f->boomTuning.k * UYTVoiceTick(&f->boomTuning, &s[2], y).band;
            y += (f->chest.now - 1) * f->chestTuning.k * UYTVoiceTick(&f->chestTuning, &s[3], y).band;
            frame[c] = x + f->amount.now * (y - x);
        }
        if (++f->blockPosition == UYT_VOICE_BLOCK) {
            f->blockPosition = 0;
            if (f->amount.step != 0) f->amount.now = f->amount.dB;
            UYTVoiceEndBlock(f, level != 0);
        }
    }
    // A broken sample from the decoder must not silence the rest of the video.
    if (!isfinite(f->voice[0][3].s1 + f->voice[f->channels - 1][3].s1 + f->boomPower + f->chestPower + f->bodyPower)) {
        float amount = f->amount.now;
        UYTVoiceReset(f);
        f->amount.now = isfinite(amount) ? amount : 0;
        for (long i = 0; i < frames * f->channels; i++) if (!isfinite(samples[i])) samples[i] = 0;
    }
}
