// Address a single array across four 64 KiB boundaries.
#include <cstdio>
#include <vector>

int main()
{
    std::vector<unsigned> data(65537);
    for (unsigned i = 0; i < data.size(); ++i)
        data[i] = i;
    for (unsigned i = 0; i < data.size(); ++i)
        if (data[i] != i)
            return 1;
    std::printf("OK: %lu contiguous bytes, %u-bit pointers\n",
                (unsigned long)(data.size() * sizeof(data[0])),
                (unsigned)(8 * sizeof(void *)));
    return 0;
}
