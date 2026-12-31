# The Bluetooth receiver of la486 (docs/bluetooth.md) for an ESP32-C6, with ESP-IDF v6.0:  idf.py build flash
cmake_minimum_required(VERSION 3.16)
set(PROJECT_VER "1")
include($ENV{IDF_PATH}/tools/cmake/project.cmake)
idf_build_set_property(MINIMAL_BUILD ON)
project(la486-ble)
