/* Host test of input/pandorydx_credit.h. Build: cc -I<ra>/input -o credit_test credit_test.c  (add -DPDX_CREDIT_HOLD=2 for a mutant) */
#include <stdio.h>
#include <stdlib.h>
#include "pandorydx_credit.h"
static int fails;
#define CHECK(c, ...) do { if (!(c)) { printf("FAIL: " __VA_ARGS__); printf("\n"); fails++; } } while (0)

/* run a press of `len` frames followed by `after` frames of nothing; fills per-frame coin/start */
static int run(int len, int after, bool *coin, bool *start)
{
   pdx_credit_t s = {0};
   int n = len + after, f;
   for (f = 0; f < n; f++)
      pdx_credit_step(&s, f < len, &coin[f], &start[f]);
   return n;
}
int main(void)
{
   bool coin[200], start[200];
   int len;
   /* the Neo Geo BIOS ignores a Start less than about 8 frames after the coin (PC test, mslug4nd, the box's own core: gap 6 = coin only, gap 10 = game starts) */
   CHECK(PDX_CREDIT_GAP >= 10, "gap between coin and Start is %d frames: a Neo Geo takes the coin and ignores the Start", PDX_CREDIT_GAP);
   for (len = 1; len <= 30; len++)
   {
      int n = run(len, 40, coin, start), f, coins = 0, starts = 0, first_coin = -1, first_start = -1;
      for (f = 0; f < n; f++)
      {
         CHECK(!(coin[f] && start[f]), "len %d: coin and Start in the same frame %d", len, f);
         if (coin[f]) { coins++; if (first_coin < 0) first_coin = f; }
         if (start[f]) { starts++; if (first_start < 0) first_start = f; }
      }
      CHECK(coins == PDX_CREDIT_COIN, "len %d: %d coin frames, want %d", len, coins, PDX_CREDIT_COIN);
      CHECK(first_coin >= 0 && first_start > first_coin, "len %d: Start (%d) not after the coin (%d)", len, first_start, first_coin);
      CHECK(first_coin >= 6, "len %d: coin at frame %d, before the 6-frame hold-back (a menu chord would insert a coin)", len, first_coin);
      CHECK(starts >= PDX_CREDIT_MIN, "len %d: Start only %d frames (a quick tap must reach the game)", len, starts);
      if (len > PDX_CREDIT_HOLD + PDX_CREDIT_COIN + PDX_CREDIT_GAP + PDX_CREDIT_MIN) /* held through the whole sequence: Start for as long as the key is down */
         CHECK(start[len - 1] && !start[len + 2], "len %d: Start must follow the key (down at %d, up at %d)", len, len - 1, len + 2);
   }
   { /* chord: 1 held, the menu opens at frame 3 -> cancel: no coin, no Start ever, even with the key still held */
      pdx_credit_t s = {0}; bool c, st, any = false; int f;
      for (f = 0; f < 60; f++)
      {
         if (f == 3) pdx_credit_cancel(&s);
         pdx_credit_step(&s, true, &c, &st);   /* key stays down */
         if (f >= 3 && (c || st)) any = true;
      }
      CHECK(!any, "a cancelled press must stay dead while the key is held");
      for (f = 0; f < 3; f++) pdx_credit_step(&s, false, &c, &st);
      for (f = 0; f < 20; f++) { pdx_credit_step(&s, f < 15, &c, &st); if (c) any = true; }
      CHECK(any, "a press after the key was let go must work again");
   }
   { /* menu extra keys (quit = button 4 = the menu's OK): only with the hotkey-enable key (Start) held */
      CHECK(!pdx_extra_key_allowed(true, false),  "quit key alone (Start not held) must not count: it is the menu's OK");
      CHECK( pdx_extra_key_allowed(true, true),   "Start + quit key must count");
      CHECK( pdx_extra_key_allowed(false, false), "no hotkey-enable key set: the extra keys work as upstream");
   }
   printf(fails ? "CREDIT TEST FAILED (%d)\n" : "CREDIT TEST OK\n", fails);
   return fails != 0;
}
