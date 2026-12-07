# UVM-стенд для Codec

Стенд проверяет выданный RTL по спецификации из `docs/huffman/`. DUT не изменяется. Эталонная модель независимо вычисляет таблицы Хаффмана и точные выходные пакеты.

## Состав

| Файл | Назначение |
|---|---|
| `codec_if.sv` | интерфейсы управления, потоков данных и памяти |
| `codec_model.svh` | эталонная модель Хаффмана и упаковка слов |
| `codec_items.svh` | транзакции, sequence, sequencer и параметры тестов |
| `codec_mem.svh` | модель памяти, задержки ответов и проверки шины |
| `codec_stream.svh` | драйверы и мониторы входного и выходного потоков |
| `codec_scoreboard.svh` | сравнение `data`, `bcnt`, `cnt`, `last` |
| `codec_coverage.svh` | функциональное покрытие и счетчики |
| `codec_env.svh` | соединение компонентов UVM |
| `codec_tests.svh` | 12 основных и 3 минимальных теста |
| `codec_tb_top.sv` | верхний модуль стенда и запись VCD |
| `run_one.sh` | запуск одного теста |
| `regress.sh` | полная регрессия |

Период тактового сигнала 10 нс. Входные сигналы меняются на отрицательном фронте, handshake проверяется перед положительным фронтом.

## Запуск

Нужны Linux или WSL2, Python 3.10+, компилятор C++, make и пакеты из `docs/huffman/assignment-1.md`.

```sh
make bootstrap JOBS=4
make smoke
chmod +x tb/*.sh reproduce_codec_*.sh
tb/regress.sh
```

Инструменты устанавливаются локально в `.tools/`. Повторный `make bootstrap` не нужен.

Запуск одного теста:

```sh
tb/run_one.sh codec_spec_example_test 2026
```

Полная регрессия использует seed `2026`, `1`, `12345`. Результаты записываются в `results/summary.txt`, `results/logs/`, `results/waves/` и `results/cov/`.

## Тесты

| Тест | Проверка |
|---|---|
| `codec_spec_example_test` | пример `abacabad` из спецификации |
| `codec_enc_sizes_test` | encode пакетов разных размеров |
| `codec_dec_sizes_test` | decode и все значения `bcnt` последнего слова |
| `codec_edge_symbols_test` | байты 00 и ff, все 256 символов, один символ в алфавите |
| `codec_long_codes_test` | коды длиной 58 бит и границы слов |
| `codec_backpressure_test` | остановка приемника и стабильность выхода |
| `codec_mem_latency_test` | задержки ответов памяти |
| `codec_bases_test` | разные базы таблиц и индексы узлов |
| `codec_repeat_test` | повторные пакеты и смена режимов |
| `codec_reset_test` | reset в простое и во время обработки |
| `codec_garbage_test` | игнорируемые поля и шум |
| `codec_random_test` | случайные пакеты с фиксированным seed |

## Минимальные воспроизведения

```sh
./reproduce_codec_01.sh
./reproduce_codec_02.sh
./reproduce_codec_03.sh
```

Каждый сценарий должен завершиться UVM FAIL: это подтверждает обнаружение дефекта. Код выхода GNU make 2 ожидаем. Лог и VCD сохраняются в `results/repro/`.

| ID | Дефект | RTL |
|---|---|---|
| CODEC-01 | выходной `bcnt` всегда равен 0 | `rtl/Codec.sv:436` |
| CODEC-02 | encode инвертирует последний бит кода `b` | `rtl/Codec.sv:100` |
| CODEC-03 | decode заменяет `c` (`0x63`) на `b` (`0x62`) | `rtl/Codec.sv:233` |

Подробные отчеты находятся в `reports/`. Пояснения для проверки и демонстрации находятся в `guide/`.
