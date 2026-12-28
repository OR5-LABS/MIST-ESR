// Upsets for the other benches: one register bit at a random time, every GAP..2*GAP cycles.
// Environment: SEU=<seed> switches it on, SEU_GAP=<cycles> (default 1500), SEU_CORES=<mask> (default 7),
// SEU_LOG=1 prints every upset.
#pragma once
#include "targets.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <vector>
struct Inject {
  std::mt19937_64 g; std::vector<int> pool[4]; int gap = 1500, mask = 7; long next = -1, count = 0;
  Inject(long salt = 0) { const char *s = getenv("SEU"), *q = getenv("SEU_GAP"), *m = getenv("SEU_CORES"); if (!s) return; if (q) gap = atoi(q); if (m) mask = atoi(m);
    g.seed(strtoull(s, 0, 0) * 1000003 + salt); int n = sizeof(targets) / sizeof(targets[0]);
    // the control registers c0, c1, c2 of the repair logic each act on one core: they count as part of it
    for (int i = 0; i < n; i++) { const char *c = strstr(targets[i].name, "u_repair__DOT__c"); if (c && c[16] >= '0' && c[16] <= '2' && !c[17] && !(mask >> (c[16] - '0') & 1)) continue;
      for (int b = 0; b < targets[i].bits; b++) pool[targets[i].who].push_back(i << 12 | b); }
    next = 20 + g() % gap; }
  // call between two clock edges; true: a bit was flipped, evaluate again
  bool step(R &r, long cycle) { if (next < 0 || cycle < next) return false; int w; do w = g() % 16 == 0 ? 3 : g() % 3; while (w < 3 && !(mask >> w & 1));
    int x; do x = pool[w][g() % pool[w].size()]; while (w < 3 && (g() & 1) && targets[x >> 12].bits > 900);
    targets[x >> 12].flip(r, x & 4095); count++; if (getenv("SEU_LOG")) printf("upset cycle %ld %s[%d]\n", cycle, targets[x >> 12].name, x & 4095); next = cycle + gap + g() % (gap + 1); return true; }
};
