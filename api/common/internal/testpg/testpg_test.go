package testpg

import (
	"context"
	"fmt"
	"os/exec"
	"slices"
	"strings"

	"github.com/jackc/pgx/v5"

	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestStaleDropsOnlyOldTestDatabases(t *testing.T) {
	now := time.Date(2026, 12, 7, 12, 0, 0, 0, time.UTC)
	ns := func(d time.Duration) string { return fmt.Sprint(now.Add(-d).UnixNano()) }
	for _, c := range []struct {
		name         string
		parsed, drop bool
	}{
		{"apparule_mig_" + ns(2*time.Hour), true, true},
		{"apparule_migrate_" + ns(25*time.Hour), true, true},
		{"apparule_seed_" + ns(61*time.Minute), true, true},
		{"apparule_template_" + ns(3*time.Hour), true, true},
		{"apparule_test_" + ns(48*time.Hour), true, true},
		{"apparule_mig_" + ns(time.Minute), true, false},
		{"apparule_seed_" + ns(59*time.Minute), true, false},
		{"apparule_test_" + ns(time.Hour), true, false},
		{"apparule_test_" + ns(-time.Hour), true, false},
		{"apparule", false, false},
		{"postgres", false, false},
		{"template1", false, false},
		{"apparule_staging_" + ns(48*time.Hour), false, false},
		{"apparule_mig_123", false, false},
		{"apparule_mig_" + ns(2*time.Hour) + "0", false, false},
		{"apparule_mig_" + ns(2*time.Hour) + "_copy", false, false},
		{"x_apparule_mig_" + ns(2*time.Hour), false, false},
		{"APPARULE_MIG_" + ns(2*time.Hour), false, false},
		{"apparule_mig_", false, false},
	} {
		if _, ok := ParseName(c.name); ok != c.parsed {
			t.Errorf("ParseName(%q) = %v; want %v", c.name, ok, c.parsed)
		}
		if got := Stale(c.name, now); got != c.drop {
			t.Errorf("Stale(%q) = %v; want %v", c.name, got, c.drop)
		}
	}
}

func TestNameRoundTripsAndRefusesUnknownPrefixes(t *testing.T) {
	for _, p := range Prefixes {
		at, ok := ParseName(Name(p))
		if !ok || time.Since(at) > time.Minute || Stale(Name(p), time.Now()) {
			t.Errorf("Name(%q) does not parse as a fresh test database", p)
		}
	}
	defer func() {
		if recover() == nil {
			t.Error("Name accepted an unknown prefix")
		}
	}()
	Name("apparule_")
}

func deadPID(t *testing.T) int {
	t.Helper()
	cmd := exec.Command("true")
	if err := cmd.Run(); err != nil {
		t.Fatal(err)
	}
	return cmd.Process.Pid
}

func TestSweepDirsRemovesOnlyFoldersWhoseRunIsGone(t *testing.T) {
	parent := t.TempDir()
	old := time.Now().Add(-2 * time.Hour)
	mk := func(name string, age time.Time, owner string) string {
		dir := filepath.Join(parent, name)
		if err := os.Mkdir(dir, 0o700); err != nil {
			t.Fatal(err)
		}
		if err := os.Mkdir(filepath.Join(dir, "data"), 0o700); err != nil {
			t.Fatal(err)
		}
		if owner != "" {
			if err := os.WriteFile(filepath.Join(dir, ownerFile), []byte(owner), 0o600); err != nil {
				t.Fatal(err)
			}
		}
		if err := os.Chtimes(dir, age, age); err != nil {
			t.Fatal(err)
		}
		return dir
	}
	me := fmt.Sprintf("%d\n%s\n", os.Getpid(), startTime(os.Getpid()))
	gone := []string{
		mk("apparule-service-pg-1", old, ""),
		mk("apparule-seed-pg-2", time.Now(), fmt.Sprintf("%d\n\n", deadPID(t))),
		mk("apparule-seed-pg-3", time.Now(), fmt.Sprintf("%d\nMon Jan  1 00:00:00 2001\n", os.Getpid())),
	}
	kept := []string{
		mk("apparule-service-pg-4", time.Now(), ""),
		mk("apparule-seed-pg-5", old, me),
		mk("other-pg-6", old, ""),
	}
	removed, err := SweepDirs(parent, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	if len(removed) != len(gone) {
		t.Errorf("removed %v; want %v", removed, gone)
	}
	for _, d := range gone {
		if _, err := os.Stat(d); !os.IsNotExist(err) {
			t.Errorf("%s was kept", d)
		}
	}
	for _, d := range kept {
		if _, err := os.Stat(d); err != nil {
			t.Errorf("%s was removed", d)
		}
	}
}

func embedded(t *testing.T) *Embedded {
	t.Helper()
	if testing.Short() {
		t.Skip("integration test")
	}
	e, err := StartEmbedded("apparule-service-pg-")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = e.Stop() })
	return e
}

// A killed run leaves its server running with no owner; the next sweep stops it.
func TestSweepDirsStopsAnOrphanedServer(t *testing.T) {
	orphan, live := embedded(t), embedded(t)
	if err := writeOwner(orphan.Dir, deadPID(t)); err != nil {
		t.Fatal(err)
	}
	pid, ok := postmasterPID(filepath.Join(orphan.Dir, "data", "postmaster.pid"))
	if !ok || !pidAlive(pid) {
		t.Fatalf("orphan server is not running")
	}
	removed, err := SweepDirs(filepath.Dir(orphan.Dir), time.Now())
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Contains(removed, orphan.Dir) || slices.Contains(removed, live.Dir) {
		t.Fatalf("removed %v; want %s and not %s", removed, orphan.Dir, live.Dir)
	}
	if pidAlive(pid) {
		t.Errorf("orphan server %d still runs", pid)
	}
	if _, err := os.Stat(orphan.Dir); !os.IsNotExist(err) {
		t.Errorf("%s was kept", orphan.Dir)
	}
	if err := execSQL(context.Background(), live.URL, `SELECT 1`); err != nil {
		t.Errorf("the live run's server was stopped: %v", err)
	}
}

// Sweep drops only an idle, unlocked leftover that the app role owns.
func TestSweepKeepsWhatALiveRunOrAnotherRoleOwns(t *testing.T) {
	e := embedded(t)
	ctx := context.Background()
	if err := EnsureAppRole(ctx, e.URL); err != nil {
		t.Fatal(err)
	}
	old := func() string {
		time.Sleep(time.Microsecond)
		return fmt.Sprintf("%s%d", Test, time.Now().Add(-2*time.Hour).UnixNano())
	}
	leftover, other, session, liveRun := old(), old(), old(), old()
	if err := execSQL(ctx, e.URL, `CREATE ROLE someoneelse`); err != nil {
		t.Fatal(err)
	}
	for _, stmt := range []string{
		`CREATE DATABASE ` + leftover + ` OWNER apparule_app`,
		`CREATE DATABASE ` + other + ` OWNER someoneelse`,
		`CREATE DATABASE ` + session + ` OWNER apparule_app`,
	} {
		if err := execSQL(ctx, e.URL, stmt); err != nil {
			t.Fatal(err)
		}
	}
	if err := CreateDB(ctx, e.URL, liveRun, ""); err != nil {
		t.Fatal(err)
	}
	u := e.URL[:strings.LastIndex(e.URL, "/")+1] + session + "?sslmode=disable"
	held, err := pgx.Connect(ctx, u)
	if err != nil {
		t.Fatal(err)
	}
	defer held.Close(ctx)

	dropped, err := Sweep(ctx, e.URL, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	if len(dropped) != 1 || dropped[0] != leftover {
		t.Fatalf("dropped %v; want [%s]", dropped, leftover)
	}
	if err := held.Ping(ctx); err != nil {
		t.Errorf("the open session was ended: %v", err)
	}
	var left []string
	rows, err := held.Query(ctx, `SELECT datname FROM pg_database WHERE datname = ANY($1) ORDER BY datname`,
		[]string{leftover, other, session, liveRun})
	if err != nil {
		t.Fatal(err)
	}
	if left, err = pgx.CollectRows(rows, pgx.RowTo[string]); err != nil {
		t.Fatal(err)
	}
	if len(left) != 3 {
		t.Errorf("left %v; want %s, %s and %s", left, other, session, liveRun)
	}
	if err := DropDB(ctx, e.URL, liveRun); err != nil {
		t.Fatal(err)
	}
	if again, err := Sweep(ctx, e.URL, time.Now()); err != nil || len(again) != 0 {
		t.Errorf("second sweep dropped %v, %v; want none", again, err)
	}
}

func TestCreateDBRefusesAnotherOwner(t *testing.T) {
	if err := CreateDB(context.Background(), "postgres://unused", Name(Test), "OWNER someoneelse"); err == nil {
		t.Fatal("CreateDB took an OWNER clause")
	}
}

func oldName(prefix string) string {
	time.Sleep(time.Microsecond)
	return fmt.Sprintf("%s%d", prefix, time.Now().Add(-2*time.Hour).UnixNano())
}

// A run's lock holds whichever database its URL and the sweep's URL name.
func TestSweepHonoursALiveRunsLockThroughAnyDatabase(t *testing.T) {
	e := embedded(t)
	ctx := context.Background()
	if err := EnsureAppRole(ctx, e.URL); err != nil {
		t.Fatal(err)
	}
	if err := execSQL(ctx, e.URL, `CREATE DATABASE apparule_otherdb`); err != nil {
		t.Fatal(err)
	}
	otherURL := e.URL[:strings.LastIndex(e.URL, "/")+1] + "apparule_otherdb?sslmode=disable"
	viaPostgres, viaOther := oldName(Template), oldName(Template)
	if err := CreateDB(ctx, e.URL, viaPostgres, ""); err != nil {
		t.Fatal(err)
	}
	if err := CreateDB(ctx, otherURL, viaOther, ""); err != nil {
		t.Fatal(err)
	}
	for _, u := range []string{otherURL, e.URL} {
		if dropped, err := Sweep(ctx, u, time.Now()); err != nil || len(dropped) != 0 {
			t.Errorf("sweep through %s dropped %v, %v; want none", u, dropped, err)
		}
	}
	left, err := List(ctx, e.URL)
	if err != nil {
		t.Fatal(err)
	}
	if !slices.Contains(left, viaPostgres) || !slices.Contains(left, viaOther) {
		t.Fatalf("left %v; want %s and %s", left, viaPostgres, viaOther)
	}
	if err := DropDB(ctx, e.URL, viaPostgres); err != nil {
		t.Fatal(err)
	}
	if err := DropDB(ctx, otherURL, viaOther); err != nil {
		t.Fatal(err)
	}
}

// startSleeper starts a process that is no postgres, standing in for a reused
// pid, and returns its pid and whether it still runs.
func startSleeper(t *testing.T) (int, func() bool) {
	t.Helper()
	cmd := exec.Command("sleep", "120")
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	done := make(chan struct{})
	go func() { _ = cmd.Wait(); close(done) }()
	t.Cleanup(func() { _ = cmd.Process.Kill(); <-done })
	return cmd.Process.Pid, func() bool {
		select {
		case <-done:
			return false
		case <-time.After(200 * time.Millisecond):
			return true
		}
	}
}

// stalePidFolder makes a dead run's folder whose postmaster.pid names pid, and
// with withPgCtl a shared pg_ctl in parent/bin that records any call.
func stalePidFolder(t *testing.T, parent, name string, pid int, withPgCtl bool) (dir, marker string) {
	t.Helper()
	dir = filepath.Join(parent, name)
	marker = filepath.Join(parent, name+".pg_ctl-called")
	if err := os.Mkdir(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(filepath.Join(dir, "data"), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "data", "postmaster.pid"), []byte(fmt.Sprintf("%d\n%s/data\n", pid, dir)), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := writeOwner(dir, deadPID(t)); err != nil {
		t.Fatal(err)
	}
	if withPgCtl {
		bin := filepath.Join(parent, binName, "bin")
		if err := os.MkdirAll(bin, 0o700); err != nil {
			t.Fatal(err)
		}
		script := "#!/bin/sh\ntouch '" + marker + "'\nkill -QUIT \"$(sed -n 1p \"$3/postmaster.pid\")\"\n"
		if err := os.WriteFile(filepath.Join(bin, "pg_ctl"), []byte(script), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	return dir, marker
}

// A stale postmaster.pid naming another live process gets that process no signal.
func TestSweepDirsSignalsOnlyThatFoldersServer(t *testing.T) {
	parent := t.TempDir()
	pid, running := startSleeper(t)
	withCtl, marker := stalePidFolder(t, parent, "apparule-seed-pg-1", pid, true)
	noCtl, _ := stalePidFolder(t, parent, "apparule-service-pg-2", pid, false)
	start := time.Now()
	removed, err := SweepDirs(parent, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	if took := time.Since(start); took > 10*time.Second {
		t.Errorf("sweep took %v", took)
	}
	if !slices.Contains(removed, withCtl) || !slices.Contains(removed, noCtl) {
		t.Errorf("removed %v; want %s and %s", removed, withCtl, noCtl)
	}
	if _, err := os.Stat(marker); err == nil {
		t.Error("pg_ctl ran against a pid that is not the folder's server")
	}
	if !running() {
		t.Errorf("unrelated process %d was killed", pid)
	}
}

// The watchdog stops only the folder's own server once the run exits.
func TestWatchSignalsOnlyThatFoldersServer(t *testing.T) {
	parent := t.TempDir()
	pid, running := startSleeper(t)
	dir, marker := stalePidFolder(t, parent, "apparule-seed-pg-1", pid, true)
	owner := exec.Command("sleep", "1")
	if err := owner.Start(); err != nil {
		t.Fatal(err)
	}
	if err := watch(dir, owner.Process.Pid); err != nil {
		t.Fatal(err)
	}
	_ = owner.Wait()
	waitGone(t, dir)
	if _, err := os.Stat(marker); err == nil {
		t.Error("the watchdog ran pg_ctl against a pid that is not the folder's server")
	}
	if !running() {
		t.Errorf("unrelated process %d was killed", pid)
	}
}

func TestWatchStopsTheFoldersServer(t *testing.T) {
	e := embedded(t)
	pid, ok := postmasterPID(filepath.Join(e.Dir, "data", "postmaster.pid"))
	if !ok || !pidAlive(pid) {
		t.Fatal("server is not running")
	}
	owner := exec.Command("sleep", "1")
	if err := owner.Start(); err != nil {
		t.Fatal(err)
	}
	if err := watch(e.Dir, owner.Process.Pid); err != nil {
		t.Fatal(err)
	}
	_ = owner.Wait()
	waitGone(t, e.Dir)
	for range 50 {
		if !pidAlive(pid) {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Errorf("server %d still runs after its run exited", pid)
}

func waitGone(t *testing.T, dir string) {
	t.Helper()
	for range 300 {
		if _, err := os.Stat(dir); os.IsNotExist(err) {
			return
		}
		time.Sleep(100 * time.Millisecond)
	}
	t.Fatalf("%s was not removed", dir)
}

func TestPostmasterArgs(t *testing.T) {
	dir := "/tmp/apparule-seed-pg-1"
	bin := "/tmp/bin"
	for _, c := range []struct {
		args string
		want bool
	}{
		{bin + "/bin/postgres -D " + dir + "/data -p 5432", true},
		{bin + "/bin/postgres -p 5432 -D " + dir + "/data", true},
		{"sleep 120", false},
		{"/usr/bin/postgres -D " + dir + "/data", false},
		{bin + "/bin/postgres -D " + dir + "/data2", false},
		{bin + "/bin/postgres -D /tmp/apparule-seed-pg-12/data", false},
		{"/bin/sh -c " + bin + "/bin/postgres -D " + dir + "/data", false},
		{"", false},
	} {
		if got := postmasterArgs(strings.Fields(c.args), dir, bin); got != c.want {
			t.Errorf("postmasterArgs(%q) = %v; want %v", c.args, got, c.want)
		}
	}
	// pg_ctl starts postgres by its resolved path, so a symlinked temp folder matches both ways.
	real := t.TempDir()
	link := filepath.Join(t.TempDir(), "link")
	if err := os.Symlink(real, link); err != nil {
		t.Fatal(err)
	}
	if real, err := filepath.EvalSymlinks(real); err != nil {
		t.Fatal(err)
	} else if !postmasterArgs([]string{real + "/bin/postgres", "-D", link + "/data"}, link, link) {
		t.Error("postmasterArgs refused the resolved path of a symlinked folder")
	}
}

// A folder that is a symlink, has a foreign owner or is not mode 0700 is
// skipped untouched, and no run supplies the pg_ctl a sweep runs.
func TestSweepDirsSkipsSymlinkedForeignAndOpenFolders(t *testing.T) {
	parent := t.TempDir()
	target := t.TempDir()
	if err := os.WriteFile(filepath.Join(target, "keep"), nil, 0o600); err != nil {
		t.Fatal(err)
	}
	link := filepath.Join(parent, "apparule-seed-pg-1")
	if err := os.Symlink(target, link); err != nil {
		t.Fatal(err)
	}
	open := filepath.Join(parent, "apparule-seed-pg-2")
	if err := os.Mkdir(open, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(open, 0o755); err != nil {
		t.Fatal(err)
	}
	mine := filepath.Join(parent, "apparule-seed-pg-3")
	if err := os.Mkdir(mine, 0o700); err != nil {
		t.Fatal(err)
	}
	if !ownedPrivateDir(mine, os.Getuid()) {
		t.Error("own 0700 folder refused")
	}
	if ownedPrivateDir(mine, os.Getuid()+1) {
		t.Error("a folder owned by another uid was accepted")
	}
	if ownedPrivateDir(link, os.Getuid()) || ownedPrivateDir(open, os.Getuid()) {
		t.Error("a symlink or a mode 0755 folder was accepted")
	}
	removed, err := SweepDirs(parent, time.Now().Add(3*StaleAfter))
	if err != nil {
		t.Fatal(err)
	}
	if len(removed) != 1 || removed[0] != mine {
		t.Errorf("removed %v; want only %s", removed, mine)
	}
	for _, p := range []string{filepath.Join(target, "keep"), open} {
		if _, err := os.Stat(p); err != nil {
			t.Errorf("%s was removed", p)
		}
	}
}
