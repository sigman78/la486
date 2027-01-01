# FreeDOS, after GAMEDEV
FLAGS = -march=i486 -Wall -s
LIBS = -lalleg -lemu

orbit.exe: orbit.c
	gcc $(FLAGS) orbit.c -o orbit.exe $(LIBS)

flat.exe: flat.cpp
	gpp $(FLAGS) flat.cpp -o flat.exe -lemu
