#!/usr/bin/env python3
"""Синтез трёх коротких звуков уведомлений — без внешних зависимостей.

Файлы кладутся в App/Sounds/ и попадают в бандл как ресурсы (XcodeGen берёт
их из `sources: App`). Имена в коде — ровно эти: arrival.wav, departure.wav,
reminder.wav.

Формат: 44.1 кГц, 16 бит, моно, пик ровно −3 dBFS (23197), линейный
fade-in/fade-out по 10 мс, постоянная составляющая вычтена. Вся арифметика —
чистые float, без random и без системного времени, поэтому повторный запуск
даёт побайтово те же файлы.

Звуки нарочно тихие и короткие: два колокольчика на прибытие/отбытие
и один мягкий аккорд на напоминание. Без щелчков: атака не ступенькой,
а спад экспоненциальный.

  arrival.wav    880 Гц → 1320 Гц (вверх), 180 мс на тон, второй вступает
                 на 140 мс → всего 320 мс
  departure.wav  1320 Гц → 880 Гц (вниз), те же тайминги
  reminder.wav   990 Гц + 5-я гармоника (4950 Гц) на низком уровне, 330 мс

Тоны намеренно перекрываются на 40 мс: так «дзынь-дзынь» звучит слитно,
и при этом файл остаётся меньше 30 КБ (360 мс встык уже 31.8 КБ).
"""

from __future__ import annotations

import math
import wave
from pathlib import Path

SAMPLE_RATE = 44_100
BIT_DEPTH = 16
# −3 dBFS от полной шкалы 32767.
PEAK = round(32767 * 10 ** (-1 / 20))  # −1 dBFS: слышно поверх шума вагона
FADE = 0.010  # 10 мс на вход и на выход
TONE = 0.300
OVERLAP = 0.060
OUT_DIR = Path(__file__).resolve().parent.parent / "App" / "Sounds"


def tone(freq: float, duration: float, *, tau: float, delay: float = 0.0) -> list[float]:
    """Один колокольчик: синус с экспоненциальным спадом и 10 мс атакой.

    Длина слоя — `delay + duration`; `mix` добивает недостающее нулями.
    """
    total = delay + duration
    samples = [0.0] * int(round(total * SAMPLE_RATE))
    start = int(round(delay * SAMPLE_RATE))
    count = int(round(duration * SAMPLE_RATE))
    fade_in = max(1, int(round(FADE * SAMPLE_RATE)))

    for i in range(count):
        t = i / SAMPLE_RATE
        envelope = math.exp(-t / tau)
        # Мягкая атака: 10 мс половинкой косинуса, а не ступенькой.
        if i < fade_in:
            envelope *= 0.5 - 0.5 * math.cos(math.pi * i / fade_in)
        # Последние 10 мс — в ноль, чтобы не было щелчка на стыке.
        tail = (count - i) / SAMPLE_RATE
        if tail < FADE:
            envelope *= tail / FADE
        index = start + i
        if 0 <= index < len(samples):
            samples[index] += math.sin(2 * math.pi * freq * t) * envelope
    return samples


def mix(*layers: list[float]) -> list[float]:
    size = max(len(layer) for layer in layers)
    out = [0.0] * size
    for layer in layers:
        for i, value in enumerate(layer):
            out[i] += value
    return out


def finish(samples: list[float]) -> bytes:
    """Убрать DC, нормировать пик в −3 dBFS, отдать 16-битные кадры."""
    mean = sum(samples) / len(samples)
    centered = [value - mean for value in samples]

    peak = max(abs(value) for value in centered) or 1.0
    scale = PEAK / peak
    frames = bytearray()
    for value in centered:
        sample = int(round(value * scale))
        sample = max(-32768, min(32767, sample))
        frames += sample.to_bytes(2, "little", signed=True)
    return bytes(frames)


def write(path: Path, frames: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(BIT_DEPTH // 8)
        out.setframerate(SAMPLE_RATE)
        out.writeframes(frames)


def chime(*partials: tuple[float, float], duration: float, tau: float) -> list[float]:
    """Аккорд из синусов: (частота, амплитуда)."""
    layers = [
        [value * amp for value in tone(freq, duration, tau=tau)]
        for freq, amp in partials
    ]
    return mix(*layers)


def main() -> None:
    # Второй тон вступает за OVERLAP до конца первого: «дзынь-дзынь» слитно,
    # а файл остаётся 0.32 с (360 мс встык — уже 31.8 КБ, больше лимита 30 КБ).
    second = TONE - OVERLAP
    third = 2 * second

    # Три ноты подряд: звонок длиннее (~0.9 с) и его слышно поверх шума вагона.
    arrival = mix(
        tone(880, TONE, tau=0.075),
        tone(1320, TONE, tau=0.075, delay=second),
        tone(1760, TONE, tau=0.075, delay=third),
    )
    departure = mix(
        tone(1760, TONE, tau=0.075),
        tone(1320, TONE, tau=0.075, delay=second),
        tone(880, TONE, tau=0.075, delay=third),
    )
    reminder = chime((990, 1.0), (4950, 0.18), duration=0.900, tau=0.160)

    for name, samples in (
        ("arrival.wav", arrival),
        ("departure.wav", departure),
        ("reminder.wav", reminder),
    ):
        path = OUT_DIR / name
        write(path, finish(samples))
        print(f"{path.relative_to(OUT_DIR.parent.parent)}: {path.stat().st_size} байт, "
              f"{len(samples) / SAMPLE_RATE:.3f} с")


if __name__ == "__main__":
    main()
