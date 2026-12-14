from backfill import is_r2, master_last, stale

OLD_MASTER = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3078437,RESOLUTION=720x1280\nhls-720.m3u8\n"
R2_MASTER = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1540000,RESOLUTION=540x960\nr2-540.m3u8\n"


def test_a_master_is_on_r2_when_it_names_r2_variants():
    assert not is_r2(OLD_MASTER)
    assert is_r2(R2_MASTER)
    assert is_r2("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nr2_0.m3u8\n")


def test_the_master_is_written_last_so_a_viewer_switches_in_one_write():
    order = master_last(["master.m3u8", "r2-540.m3u8", "r2-5400000000000.ts", "r2-720.m3u8"])
    assert order[-1] == "master.m3u8" and len(order) == 4
    assert master_last(["r2_0.m3u8"]) == ["r2_0.m3u8"]


def test_prune_deletes_only_the_old_ladder():
    files = ["master.m3u8", "poster.jpg", "upload-poster.jpg", "hls-720.m3u8", "hls-7200000000000.ts", "v0.m3u8", "v0_000.ts", "r2-540.m3u8", "r2-5400000000000.ts", "r2_0_000.ts"]
    assert stale(files) == ["hls-720.m3u8", "hls-7200000000000.ts", "v0.m3u8", "v0_000.ts"]
