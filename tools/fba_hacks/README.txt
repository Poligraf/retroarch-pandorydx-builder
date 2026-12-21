Made core-patches/fbalpha2012.patch (the Neo Geo hack sets of the box's own FBA core). Run on a PC:
  stock.so  = the box's /usr/lib/libretro/fbalpha2012_libretro.so (copied by tools/dump_stock_cores.sh), in the folder you run from
  drv.pkl   = bd.Elf(stock.so).drivers() and bd.Elf(our core).drivers() pickled as (stock, ours)
  gen.py <folder with the zips>  generates the driver code for every stock-only Neo Geo set that has a zip there; the output is appended
  to d_neogeo.cpp and the two driver lists, and git diff makes the patch. The picture of every set is then compared with the stock core.
Not needed to build the port: the patch is committed.
