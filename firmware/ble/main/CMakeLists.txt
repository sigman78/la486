idf_component_register(SRCS "main.c" "radio.c" "line.c" "hid_map.c" "pad.c" INCLUDE_DIRS "."
    REQUIRES bt nvs_flash esp_driver_uart esp_driver_gpio esp_driver_usb_serial_jtag esp_timer esp_app_format)
# radio.c: the time of the first packet of a connection
target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,--wrap=r_ble_lll_conn_master_common_init" "-Wl,--wrap=r_ble_ll_init_rx_pkt_in")
