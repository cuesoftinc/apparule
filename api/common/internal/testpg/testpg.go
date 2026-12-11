// Package testpg makes the databases and embedded servers tests use, and
// clears the ones a killed run left behind.
package testpg

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"testing"
	"time"

	embeddedpostgres "github.com/fergusstrange/embedded-postgres"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// Every database a test makes is named <prefix><Unix nanoseconds>.
const (
	Mig      = "apparule_mig_"
	Migrate  = "apparule_migrate_"
	Seed     = "apparule_seed_"
	Server   = "apparule_server_"
	Template = "apparule_template_"
	Test     = "apparule_test_"
)

// Prefixes lists every test database prefix; Sweep drops only these.
var Prefixes = []string{Mig, Migrate, Seed, Server, Template, Test}

// AppRole owns every test database; Sweep drops no database another role owns.
const AppRole = "apparule_app"

// DirPrefixes lists the temporary folders that hold an embedded server's data.
var DirPrefixes = []string{"apparule-service-pg-", "apparule-seed-pg-", "apparule-server-pg-"}

// StaleAfter is the least age of a leftover Sweep drops, on top of its owner being gone.
const StaleAfter = time.Hour

// lockClass is the first key of the advisory lock a run holds on each of its databases.
const lockClass int32 = 0x41505052

// LockDB is the database every lock session connects to, whatever database the
// URL names: Postgres keys an advisory lock by the session's database, so one
// fixed database makes a run's lock visible to a sweep through any URL.
const LockDB = "postgres"

// lockConfig is superURL pointed at LockDB.
func lockConfig(superURL, app string) (*pgx.ConnConfig, error) {
	cfg, err := pgx.ParseConfig(superURL)
	if err != nil {
		return nil, err
	}
	cfg.Database = LockDB
	cfg.RuntimeParams["application_name"] = app
	return cfg, nil
}

// A nanosecond count has 19 digits from 2001 to 2286.
var namePattern = regexp.MustCompile(`^(apparule_[a-z]+_)([0-9]{19})$`)

// Name returns a new database name under a known prefix.
func Name(prefix string) string {
	if !known(prefix) {
		panic("testpg: unknown prefix " + prefix)
	}
	return fmt.Sprintf("%s%d", prefix, time.Now().UnixNano())
}

func known(prefix string) bool {
	for _, p := range Prefixes {
		if p == prefix {
			return true
		}
	}
	return false
}

// ParseName returns when a test database was named, and false for any name
// that is not a known prefix followed by a nanosecond count.
func ParseName(name string) (time.Time, bool) {
	m := namePattern.FindStringSubmatch(name)
	if m == nil || !known(m[1]) {
		return time.Time{}, false
	}
	ns, err := strconv.ParseInt(m[2], 10, 64)
	if err != nil {
		return time.Time{}, false
	}
	return time.Unix(0, ns), true
}

// Stale reports whether name is a test database older than StaleAfter at now.
func Stale(name string, now time.Time) bool {
	at, ok := ParseName(name)
	return ok && now.Sub(at) > StaleAfter
}

// A keeper is the session that holds this process's lock on each of its
// databases on one server; the server frees the locks when the process dies.
type keeper struct {
	mu    sync.Mutex
	conn  *pgx.Conn
	names map[string]bool
}

var (
	mu      sync.Mutex
	created = map[string]string{}
	keepers = map[string]*keeper{}
)

func keeperFor(ctx context.Context, superURL string) (*keeper, error) {
	mu.Lock()
	defer mu.Unlock()
	if k := keepers[superURL]; k != nil {
		return k, nil
	}
	cfg, err := lockConfig(superURL, "testpg-keeper")
	if err != nil {
		return nil, err
	}
	c, err := pgx.ConnectConfig(ctx, cfg)
	if err != nil {
		return nil, err
	}
	k := &keeper{conn: c, names: map[string]bool{}}
	keepers[superURL] = k
	return k, nil
}

func hold(ctx context.Context, superURL, name string) error {
	k, err := keeperFor(ctx, superURL)
	if err != nil {
		return err
	}
	k.mu.Lock()
	defer k.mu.Unlock()
	var ok bool
	if err := k.conn.QueryRow(ctx, `SELECT pg_try_advisory_lock($1, hashtext($2))`, lockClass, name).Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return fmt.Errorf("testpg: another session holds the lock for %s", name)
	}
	k.names[name] = true
	return nil
}

// release frees the lock on name, and closes the keeper once it holds none, so
// a later server on the same port gets a fresh session.
func release(ctx context.Context, superURL, name string) error {
	mu.Lock()
	defer mu.Unlock()
	k := keepers[superURL]
	if k == nil {
		return nil
	}
	k.mu.Lock()
	defer k.mu.Unlock()
	if !k.names[name] {
		return nil
	}
	delete(k.names, name)
	_, err := k.conn.Exec(ctx, `SELECT pg_advisory_unlock($1, hashtext($2))`, lockClass, name)
	if len(k.names) == 0 {
		_ = k.conn.Close(ctx)
		delete(keepers, superURL)
	}
	return err
}

// CreateDB locks name for this process, then runs CREATE DATABASE name OWNER
// AppRole with the given clause (TEMPLATE).
func CreateDB(ctx context.Context, superURL, name, clause string) error {
	if _, ok := ParseName(name); !ok {
		return fmt.Errorf("testpg: %q is not a test database name", name)
	}
	if strings.Contains(strings.ToUpper(clause), "OWNER") {
		return fmt.Errorf("testpg: CreateDB sets the owner itself, got %q", clause)
	}
	if err := hold(ctx, superURL, name); err != nil {
		return err
	}
	if err := execSQL(ctx, superURL, `CREATE DATABASE `+name+` OWNER `+AppRole+` `+clause); err != nil {
		_ = release(ctx, superURL, name)
		return err
	}
	mu.Lock()
	created[name] = superURL
	mu.Unlock()
	return nil
}

// Leaked returns the databases this process created that are still on their server.
func Leaked(ctx context.Context) ([]string, error) {
	mu.Lock()
	byServer := map[string][]string{}
	for name, url := range created {
		byServer[url] = append(byServer[url], name)
	}
	mu.Unlock()
	var out []string
	for url, names := range byServer {
		c, err := pgx.Connect(ctx, url)
		if err != nil {
			return nil, err
		}
		rows, err := c.Query(ctx, `SELECT datname FROM pg_database WHERE datname = ANY($1) ORDER BY datname`, names)
		if err != nil {
			c.Close(ctx)
			return nil, err
		}
		left, err := pgx.CollectRows(rows, pgx.RowTo[string])
		c.Close(ctx)
		if err != nil {
			return nil, err
		}
		out = append(out, left...)
	}
	return out, nil
}

// CheckLeaks prints and fails a run whose databases outlived it; call it from
// TestMain after the package's own cleanup, while the server still runs.
func CheckLeaks(exit int) int {
	left, err := Leaked(context.Background())
	if err != nil {
		fmt.Fprintf(os.Stderr, "testpg: leak check: %v\n", err)
		return max(exit, 1)
	}
	mu.Lock()
	n := len(created)
	mu.Unlock()
	fmt.Fprintf(os.Stderr, "testpg: %d test databases created, %d left behind %v\n", n, len(left), left)
	if len(left) > 0 {
		return max(exit, 1)
	}
	return exit
}

// DropDB drops a database this process created, closing any connection still
// open on it, then frees its lock.
func DropDB(ctx context.Context, superURL, name string) error {
	if err := execSQL(ctx, superURL, `DROP DATABASE IF EXISTS `+name+` WITH (FORCE)`); err != nil {
		return err
	}
	return release(ctx, superURL, name)
}

// Create makes a test database and drops it when the test ends.
func Create(t testing.TB, superURL, name, clause string) {
	t.Helper()
	if err := CreateDB(context.Background(), superURL, name, clause); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if err := DropDB(context.Background(), superURL, name); err != nil {
			t.Errorf("drop %s: %v", name, err)
		}
	})
}

// List returns every test database on the server that AppRole owns, stale or not.
func List(ctx context.Context, superURL string) ([]string, error) {
	c, err := pgx.Connect(ctx, superURL)
	if err != nil {
		return nil, err
	}
	defer c.Close(ctx)
	return list(ctx, c)
}

func list(ctx context.Context, c *pgx.Conn) ([]string, error) {
	rows, err := c.Query(ctx, `SELECT d.datname FROM pg_database d JOIN pg_roles r ON r.oid = d.datdba
		WHERE r.rolname = $1 ORDER BY d.datname`, AppRole)
	if err != nil {
		return nil, err
	}
	names, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return nil, err
	}
	var out []string
	for _, n := range names {
		if _, ok := ParseName(n); ok {
			out = append(out, n)
		}
	}
	return out, nil
}

// Sweep drops the test databases a killed run left behind and returns their
// names: AppRole owns each, it is older than StaleAfter, no session holds its
// lock and none is connected to it.
func Sweep(ctx context.Context, superURL string, now time.Time) ([]string, error) {
	c, err := pgx.Connect(ctx, superURL)
	if err != nil {
		return nil, err
	}
	defer c.Close(ctx)
	cfg, err := lockConfig(superURL, "testpg-sweep")
	if err != nil {
		return nil, err
	}
	lk, err := pgx.ConnectConfig(ctx, cfg)
	if err != nil {
		return nil, fmt.Errorf("testpg: sweep lock session: %w", err)
	}
	defer lk.Close(ctx)
	names, err := list(ctx, c)
	if err != nil {
		return nil, err
	}
	var dropped []string
	for _, n := range names {
		if !Stale(n, now) {
			continue
		}
		var free bool
		if err := lk.QueryRow(ctx, `SELECT pg_try_advisory_lock($1, hashtext($2))`, lockClass, n).Scan(&free); err != nil {
			return dropped, err
		}
		if !free {
			continue
		}
		var busy bool
		if err := c.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = $1)`, n).Scan(&busy); err != nil {
			return dropped, err
		}
		if busy {
			if _, err := lk.Exec(ctx, `SELECT pg_advisory_unlock($1, hashtext($2))`, lockClass, n); err != nil {
				return dropped, err
			}
			continue
		}
		_, err := c.Exec(ctx, `DROP DATABASE IF EXISTS `+n)
		_, unlockErr := lk.Exec(ctx, `SELECT pg_advisory_unlock($1, hashtext($2))`, lockClass, n)
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "55006" {
			continue
		}
		if err != nil {
			return dropped, err
		}
		if unlockErr != nil {
			return dropped, unlockErr
		}
		dropped = append(dropped, n)
	}
	return dropped, nil
}

// An embedded server's folder holds an owner file naming the test process,
// so a sweep can tell a live run's server from a killed run's.
const ownerFile = "owner"

// Embedded is a Postgres server in a folder of its own under the temp folder.
type Embedded struct {
	URL string
	Dir string
	pg  *embeddedpostgres.EmbeddedPostgres
}

var sweepTempOnce sync.Once

// SweepTemp runs SweepDirs on the temp folder once per process.
func SweepTemp() {
	sweepTempOnce.Do(func() {
		if _, err := SweepDirs(os.TempDir(), time.Now()); err != nil {
			fmt.Fprintf(os.Stderr, "testpg: sweep %s: %v\n", os.TempDir(), err)
		}
	})
}

// StartEmbedded sweeps the temp folder, then starts a server in a new folder
// named dirPrefix<random> and a watchdog that stops it if this process dies first.
func StartEmbedded(dirPrefix string) (*Embedded, error) {
	if !dirPrefixed(dirPrefix) {
		return nil, fmt.Errorf("testpg: unknown folder prefix %q", dirPrefix)
	}
	SweepTemp()
	dir, err := os.MkdirTemp("", dirPrefix)
	if err != nil {
		return nil, err
	}
	if err := writeOwner(dir, os.Getpid()); err != nil {
		_ = os.RemoveAll(dir)
		return nil, err
	}
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		_ = os.RemoveAll(dir)
		return nil, err
	}
	port := uint32(l.Addr().(*net.TCPAddr).Port)
	_ = l.Close()
	pg := embeddedpostgres.NewDatabase(embeddedpostgres.DefaultConfig().Port(port).
		RuntimePath(filepath.Join(dir, "run")).DataPath(filepath.Join(dir, "data")).StartTimeout(2 * time.Minute))
	if err := pg.Start(); err != nil {
		_ = os.RemoveAll(dir)
		return nil, fmt.Errorf("embedded postgres: %w", err)
	}
	if err := watch(dir, os.Getpid()); err != nil {
		_ = pg.Stop()
		_ = os.RemoveAll(dir)
		return nil, err
	}
	return &Embedded{
		URL: fmt.Sprintf("postgres://postgres:postgres@127.0.0.1:%d/postgres?sslmode=disable", port),
		Dir: dir,
		pg:  pg,
	}, nil
}

// Stop stops the server and removes its folder.
func (e *Embedded) Stop() error {
	err := e.pg.Stop()
	return errors.Join(err, os.RemoveAll(e.Dir))
}

// watch starts a shell in its own process group that waits for pid to exit,
// then stops the server in dir and removes the folder.
func watch(dir string, pid int) error {
	const script = `while kill -0 "$1" 2>/dev/null; do sleep 1; done
pid=$(sed -n 1p "$2/data/postmaster.pid" 2>/dev/null)
case "$pid" in ''|*[!0-9]*) pid= ;; esac
real=$(cd "$2" 2>/dev/null && pwd -P)
if [ -n "$pid" ] && [ -n "$real" ]; then
  args=" $(ps -o args= -p "$pid" 2>/dev/null) "
  case "$args" in
    " $2/run/bin/postgres "*|" $real/run/bin/postgres "*)
      case "$args" in
        *" -D $2/data "*|*" -D $real/data "*) "$2/run/bin/pg_ctl" stop -D "$2/data" -m immediate -w >/dev/null 2>&1 ;;
      esac ;;
  esac
fi
rm -rf "$2"`
	cmd := exec.Command("/bin/sh", "-c", script, "testpg-watch", strconv.Itoa(pid), dir)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	if err := cmd.Start(); err != nil {
		return fmt.Errorf("testpg: watchdog: %w", err)
	}
	return cmd.Process.Release()
}

func writeOwner(dir string, pid int) error {
	return os.WriteFile(filepath.Join(dir, ownerFile), []byte(strconv.Itoa(pid)+"\n"+startTime(pid)+"\n"), 0o600)
}

// startTime is when pid started as ps prints it, so a reused pid reads as a different process.
func startTime(pid int) string {
	out, err := exec.Command("ps", "-o", "lstart=", "-p", strconv.Itoa(pid)).Output()
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(out))
}

// ownerAlive reports whether the folder's owner file names a running process;
// known is false when the folder has no readable owner file.
func ownerAlive(dir string) (alive, known bool) {
	b, err := os.ReadFile(filepath.Join(dir, ownerFile))
	if err != nil {
		return false, false
	}
	lines := strings.SplitN(string(b), "\n", 3)
	pid, err := strconv.Atoi(strings.TrimSpace(lines[0]))
	if err != nil || pid <= 0 {
		return false, false
	}
	if !pidAlive(pid) {
		return false, true
	}
	if len(lines) > 1 {
		if want := strings.TrimSpace(lines[1]); want != "" {
			if got := startTime(pid); got != "" && got != want {
				return false, true
			}
		}
	}
	return true, true
}

// SweepDirs stops the server in each embedded-server folder in parent whose
// test process is gone, removes the folder, and returns the removed paths. A
// folder with no owner file is taken as gone once older than StaleAfter.
func SweepDirs(parent string, now time.Time) ([]string, error) {
	entries, err := os.ReadDir(parent)
	if err != nil {
		return nil, err
	}
	var removed []string
	var errs []error
	for _, e := range entries {
		if !e.IsDir() || !dirPrefixed(e.Name()) {
			continue
		}
		dir := filepath.Join(parent, e.Name())
		alive, known := ownerAlive(dir)
		if alive {
			continue
		}
		if !known {
			info, err := e.Info()
			if err != nil || now.Sub(info.ModTime()) <= StaleAfter {
				continue
			}
		}
		if err := stopServer(dir); err != nil {
			errs = append(errs, err)
			continue
		}
		if err := os.RemoveAll(dir); err != nil {
			errs = append(errs, err)
			continue
		}
		removed = append(removed, dir)
	}
	return removed, errors.Join(errs...)
}

func dirPrefixed(name string) bool {
	for _, p := range DirPrefixes {
		if strings.HasPrefix(name, p) {
			return true
		}
	}
	return false
}

// stopServer stops a server still running on dir/data, and fails if it cannot.
// It signals only a process that is this folder's postmaster: a stale
// postmaster.pid can name any process once its pid is reused.
func stopServer(dir string) error {
	data := filepath.Join(dir, "data")
	pid, ok := postmasterPID(filepath.Join(data, "postmaster.pid"))
	if !ok || !pidAlive(pid) {
		return nil
	}
	ours, err := isPostmasterOf(pid, dir)
	if err != nil {
		if !pidAlive(pid) {
			return nil
		}
		return fmt.Errorf("testpg: read pid %d named in %s: %w", pid, dir, err)
	}
	if !ours {
		return nil
	}
	if pgCtl := filepath.Join(dir, "run", "bin", "pg_ctl"); fileExists(pgCtl) {
		if out, err := exec.Command(pgCtl, "stop", "-D", data, "-m", "immediate", "-w").CombinedOutput(); err != nil && pidAlive(pid) {
			return fmt.Errorf("testpg: stop server in %s: %v: %s", dir, err, strings.TrimSpace(string(out)))
		}
		return nil
	}
	if err := syscall.Kill(pid, syscall.SIGQUIT); err != nil {
		return err
	}
	for range 100 {
		if !pidAlive(pid) {
			return nil
		}
		time.Sleep(100 * time.Millisecond)
	}
	return fmt.Errorf("testpg: server %d in %s did not stop", pid, dir)
}

// isPostmasterOf reports whether pid runs dir/run/bin/postgres -D dir/data,
// either path as given or with its symlinks resolved, as pg_ctl prints them.
func isPostmasterOf(pid int, dir string) (bool, error) {
	out, err := exec.Command("ps", "-o", "args=", "-p", strconv.Itoa(pid)).Output()
	if err != nil {
		return false, err
	}
	return postmasterArgs(strings.Fields(string(out)), dir), nil
}

func postmasterArgs(args []string, dir string) bool {
	dirs := []string{filepath.Clean(dir)}
	if real, err := filepath.EvalSymlinks(dir); err == nil && real != dirs[0] {
		dirs = append(dirs, real)
	}
	in := func(p, sub string) bool {
		for _, d := range dirs {
			if p == filepath.Join(d, sub) {
				return true
			}
		}
		return false
	}
	if len(args) == 0 || !in(args[0], "run/bin/postgres") {
		return false
	}
	for i := 1; i+1 < len(args); i++ {
		if args[i] == "-D" && in(args[i+1], "data") {
			return true
		}
	}
	return false
}

func fileExists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}

func postmasterPID(pidFile string) (int, bool) {
	b, err := os.ReadFile(pidFile)
	if err != nil {
		return 0, false
	}
	pid, err := strconv.Atoi(strings.TrimSpace(strings.SplitN(string(b), "\n", 2)[0]))
	return pid, err == nil && pid > 0
}

func pidAlive(pid int) bool {
	err := syscall.Kill(pid, 0)
	return err == nil || errors.Is(err, syscall.EPERM)
}

// EnsureAppRole makes the non-superuser role the tests connect as. Packages
// run in parallel on one server, so a role another package just made is fine.
func EnsureAppRole(ctx context.Context, superURL string) error {
	err := execSQL(ctx, superURL, `DO $$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'apparule_app') THEN
		CREATE ROLE apparule_app LOGIN PASSWORD 'app' NOSUPERUSER NOBYPASSRLS; END IF; END $$`)
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && (pgErr.Code == "23505" || pgErr.Code == "42710") {
		return nil
	}
	return err
}

func execSQL(ctx context.Context, superURL, stmt string) error {
	c, err := pgx.Connect(ctx, superURL)
	if err != nil {
		return err
	}
	defer c.Close(ctx)
	_, err = c.Exec(ctx, stmt)
	return err
}
