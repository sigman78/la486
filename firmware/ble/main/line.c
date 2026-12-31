// The serial line to the FPGA (docs/bluetooth.md) and the C6's own USB port.
#include "app.h"
#include "driver/gpio.h"
#include "driver/uart.h"
#include "driver/usb_serial_jtag.h"
#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "freertos/semphr.h"
#include "freertos/stream_buffer.h"
#include "freertos/task.h"
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

enum { UART = UART_NUM_1, TO_FPGA = GPIO_NUM_0, FROM_FPGA_PIN = GPIO_NUM_1, BAUD = 1000000 };
typedef struct { uint8_t n, b[11]; } report_t;

static QueueHandle_t reports;
static StreamBufferHandle_t text;
static SemaphoreHandle_t one_line;
static TaskHandle_t writer_task;

// Reports first. Text goes out in small pieces, so that no more than the UART's own 128 bytes are ahead of a report.
static void writer(void *arg)
{
    for (;;) {
        ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
        for (;;) {
            report_t r;
            uint8_t piece[16];
            size_t n;
            if (xQueueReceive(reports, &r, 0)) uart_write_bytes(UART, r.b, r.n);
            else if ((n = xStreamBufferReceive(text, piece, sizeof piece, 0))) uart_write_bytes(UART, piece, n);
            else break;
        }
    }
}

static void report(uint8_t kind, const uint8_t *b, int n)
{
    report_t r = {.n = n + 2, .b = {kind}};
    uint8_t sum = kind;
    for (int i = 0; i < n; i++) sum += r.b[i + 1] = b[i];
    r.b[n + 1] = -sum;
    if (xQueueSend(reports, &r, 0)) xTaskNotifyGive(writer_task);
}

void send_alive(uint8_t kinds) { report(0x80, &kinds, 1); }

void send_keyboard(uint8_t mods, const uint8_t key[4])
{
    report(0x81, (uint8_t[]){mods, key[0], key[1], key[2], key[3]}, 5);
}

void send_mouse(uint8_t buttons, int dx, int dy)
{
    do {
        int x = dx < -127 ? -127 : dx > 127 ? 127 : dx, y = dy < -127 ? -127 : dy > 127 ? 127 : dy;
        report(0x82, (uint8_t[]){buttons, x, y}, 3);
        dx -= x; dy -= y;
    } while (dx || dy);
}

void send_pad(uint16_t buttons, const uint8_t axis[4])
{
    report(0x83, (uint8_t[]){buttons >> 4, buttons & 15, axis[0], axis[1], axis[2], axis[3]}, 6);
}

static void put(port_t to, const char *b, size_t n, int ms)     // ms: how long to wait for room; 0: all of it at once or nothing
{
    if (!xSemaphoreTake(one_line, ms ? portMAX_DELAY : 0)) return;
    if (to == FROM_USB) {
        usb_serial_jtag_write_bytes(b, n, pdMS_TO_TICKS(ms));
    } else if (to == FROM_FPGA && (ms || xStreamBufferSpacesAvailable(text) >= n)) {
        xStreamBufferSend(text, b, n, pdMS_TO_TICKS(ms));
        xTaskNotifyGive(writer_task);
    }
    xSemaphoreGive(one_line);
}

static void line(port_t to, int ms, const char *format, va_list a)
{
    char b[160];
    int n = vsnprintf(b, sizeof b - 2, format, a);
    if (n > (int)sizeof b - 3) n = sizeof b - 3;
    for (int i = 0; i < n; i++)
        if (b[i] < ' ' || b[i] > '~') b[i] = '?';
    b[n++] = '\r'; b[n++] = '\n';
    put(to, b, n, ms);
}

void say(port_t to, const char *format, ...)
{
    va_list a;
    va_start(a, format);
    line(to, 50, format, a);
    va_end(a);
}

void say_if_room(port_t to, const char *format, ...)
{
    va_list a;
    va_start(a, format);
    line(to, 0, format, a);
    va_end(a);
}

void say_wait(port_t to) { put(to, "", 1, 50); }

static int log_line(const char *format, va_list a)
{
    char b[200] = "# ";
    int n = 2 + vsnprintf(b + 2, sizeof b - 2, format, a);
    if (n > (int)sizeof b - 1) { n = sizeof b - 1; b[n - 1] = '\n'; }
    if (usb_serial_jtag_is_connected()) put(FROM_USB, b, n, 0);
    return n;
}

typedef struct { port_t from; int n; char b[80]; } incoming_t;

static void take(incoming_t *in, uint8_t c)
{
    if (c >= 0x80) {                                            // from the FPGA: the keyboard's lights
        if (in->from == FROM_FPGA) tell(&(event_t){.what = EV_LIGHTS, .status = c & 7});
    } else if (c < ' ') {
        if (c == '\n' && !in->n) return;                        // the second half of CR LF
        event_t e = {.what = EV_COMMAND, .from = in->from};
        memcpy(e.text, in->b, in->n);
        in->n = 0;
        tell(&e);
    } else if (in->n < (int)sizeof in->b - 1) {
        in->b[in->n++] = c;
    }
}

static void uart_reader(void *arg)
{
    static incoming_t in = {.from = FROM_FPGA};
    uint8_t c;
    for (;;)
        if (uart_read_bytes(UART, &c, 1, portMAX_DELAY) == 1) take(&in, c);
}

static void usb_reader(void *arg)
{
    static incoming_t in = {.from = FROM_USB};
    uint8_t b[64];
    for (;;) {
        int n = usb_serial_jtag_read_bytes(b, sizeof b, portMAX_DELAY);
        for (int i = 0; i < n; i++) take(&in, b[i]);
    }
}

void line_start(void)
{
    reports = xQueueCreate(32, sizeof(report_t));
    text = xStreamBufferCreate(4096, 1);
    one_line = xSemaphoreCreateMutex();

    uart_config_t c = {.baud_rate = BAUD, .data_bits = UART_DATA_8_BITS, .parity = UART_PARITY_DISABLE, .stop_bits = UART_STOP_BITS_1,
        .flow_ctrl = UART_HW_FLOWCTRL_DISABLE, .source_clk = UART_SCLK_DEFAULT};
    ESP_ERROR_CHECK(uart_driver_install(UART, 512, 0, 0, NULL, 0));
    ESP_ERROR_CHECK(uart_param_config(UART, &c));
    ESP_ERROR_CHECK(uart_set_pin(UART, TO_FPGA, FROM_FPGA_PIN, UART_PIN_NO_CHANGE, UART_PIN_NO_CHANGE));
    gpio_set_drive_capability(TO_FPGA, GPIO_DRIVE_CAP_0);       // the FPGA may be without power
    gpio_pullup_en(FROM_FPGA_PIN);
    usb_serial_jtag_driver_config_t u = {.tx_buffer_size = 4096, .rx_buffer_size = 512};
    ESP_ERROR_CHECK(usb_serial_jtag_driver_install(&u));

    xTaskCreate(writer, "writer", 3072, NULL, 20, &writer_task);
    xTaskCreate(uart_reader, "uart", 3072, NULL, 10, NULL);
    xTaskCreate(usb_reader, "usb", 3072, NULL, 10, NULL);
    esp_log_set_vprintf(log_line);
}
