@echo off
c:
cd \bench\coremark
echo CoreMark performance runs
coremark.exe 0 0 0x66 1100 > perf1.log
coremark.exe 0 0 0x66 1100 > perf2.log
coremark.exe 0 0 0x66 1100 > perf3.log
echo CoreMark validation run
coremark.exe 0x3415 0x3415 0x66 1100 > valid.log
type valid.log
echo See C:\BENCH\COREMARK\PERF1.LOG, PERF2.LOG, PERF3.LOG and VALID.LOG
cd \
