#!/usr/bin/env python3
"""Host-only: apply the candidate to a scratch tree, exercise its actual C probe, work, health and PM paths on fakes.

Usage: python3 tools/test-sc8886.py /path/to/unpatched/kernel
Never accesses I2C, sysfs, a live kernel or the source tree for writes.
"""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

STUBS = r'''
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#define BIT(n) (1U << (n))
#define GENMASK(h,l) ((~0U >> (31-(h))) & (~0U << (l)))
#define min(a,b) ((a)<(b)?(a):(b))
#define READ_ONCE(x) (x)
#define WRITE_ONCE(x,y) ((x)=(y))
#define HZ 1000
#define atomic_read(p) (*(p))
#define atomic_inc(p) (++*(p))
#define atomic_set(p,v) (*(p)=(v))
#define min3(a,b,c) min(min(a,b),c)
#define dev_err_probe(dev,err,...) (err)
#define dev_info(...) ((void)0)
#define IS_ERR(p) false
#define PTR_ERR(p) (-EIO)
#define INIT_DELAYED_WORK(...) ((void)0)
#define devm_add_action_or_reset(...) 0
#define devm_request_irq(...) 0
#define device_init_wakeup(...) 0
#define dev_pm_set_wake_irq(...) 0
#define devm_gpiod_get(...) 1
#define gpiod_to_irq(pin) ((pin) ? 87 : -1)
#define devm_power_supply_register(d,desc,cfg) ((void)(cfg), &ac)
#define of_machine_is_compatible(name) (board_match)
#define of_device_is_compatible(node,name) (node_match)
typedef unsigned int u32;
#define dev_err_ratelimited(...) ((void)0)
#define msecs_to_jiffies(x) (x)
#define to_delayed_work(w) (w)
#define container_of(w,t,m) ((t *)(w))
#define dev_get_drvdata(dev) (&b)
#define power_supply_get_drvdata(psy) (&b)
#define system_freezable_power_efficient_wq 0
#define IRQ_HANDLED 1
typedef int irqreturn_t;
struct work_struct { int delay, disabled; };
struct device { int of_node; } dev;
struct i2c_client { int addr; } client;
struct power_supply_config { int of_node; void *drv_data; };
static int board_match, node_match, rev, writes, replug, design;
static const char *model;
static int device_property_read_u32(struct device *d, const char *n, u32 *v) {
 if (!strcmp(n,"board-version")) *v=rev;
 else if (!strcmp(n,"ti,charge-current")) *v=3000000;
 else if (!strcmp(n,"ti,max-charge-voltage")) *v=8700000;
 else if (!strcmp(n,"ti,max-input-current") || !strcmp(n,"ti,input-current-dc")) *v=2000000;
 else return -EINVAL;
 return 0;
}
struct power_supply { int events; } gauge, ac;
enum power_supply_property { POWER_SUPPLY_PROP_STATUS, POWER_SUPPLY_PROP_PRESENT,
 POWER_SUPPLY_PROP_CAPACITY_LEVEL, POWER_SUPPLY_PROP_TEMP, POWER_SUPPLY_PROP_VOLTAGE_NOW,
 POWER_SUPPLY_PROP_CONSTANT_CHARGE_CURRENT_MAX, POWER_SUPPLY_PROP_CONSTANT_CHARGE_VOLTAGE_MAX,
 POWER_SUPPLY_PROP_HEALTH, POWER_SUPPLY_PROP_ONLINE, POWER_SUPPLY_PROP_INPUT_CURRENT_LIMIT,
 POWER_SUPPLY_PROP_MANUFACTURER, POWER_SUPPLY_PROP_MODEL_NAME,
 POWER_SUPPLY_PROP_VOLTAGE_MAX_DESIGN, POWER_SUPPLY_PROP_CONSTANT_CHARGE_CURRENT,
 POWER_SUPPLY_PROP_CONSTANT_CHARGE_VOLTAGE, POWER_SUPPLY_PROP_INPUT_VOLTAGE_LIMIT };
enum { POWER_SUPPLY_STATUS_UNKNOWN, POWER_SUPPLY_STATUS_CHARGING, POWER_SUPPLY_STATUS_DISCHARGING,
 POWER_SUPPLY_STATUS_NOT_CHARGING, POWER_SUPPLY_STATUS_FULL };
enum { POWER_SUPPLY_HEALTH_UNKNOWN, POWER_SUPPLY_HEALTH_GOOD, POWER_SUPPLY_HEALTH_UNSPEC_FAILURE,
 POWER_SUPPLY_HEALTH_OVERHEAT, POWER_SUPPLY_HEALTH_CALIBRATION_REQUIRED };
#define POWER_SUPPLY_CAPACITY_LEVEL_NORMAL 3
union power_supply_propval { int intval; const char *strval; };
enum { CHARGE_CURRENT, INPUT_CURRENT, INPUT_CURRENT_DPM, AC_STAT, EN_LWPWR, WDTWR_ADJ };
struct bq25700_device {
 struct work_struct irq_work;
 int sc_status, sbs_status, iin_cap, acok, regmap, rmap_fields[6], acok_edges;
 unsigned int faults;
 struct device *dev;
 struct i2c_client *client;
 struct { unsigned ichg, max_chg_vol; } init_data;
 struct power_supply *supply_charger;
} b;
static int prop[16], reg[64], field[6], pin, failreg, failprop, failfield, no_pack;
static int skip_cv, stale_dpm, drop_on_check, bad_write, services, refs;
static int queue_delayed_work(int q, struct work_struct *w, int delay) {
 if (!w->disabled && !w->delay) w->delay=delay;
 return 1;
}
static void mod_delayed_work(int q, struct work_struct *w, int delay) { if (!w->disabled) w->delay=delay; }
static void disable_delayed_work_sync(struct work_struct *w) { w->disabled=1; w->delay=0; }
static void enable_delayed_work(struct work_struct *w) { w->disabled=0; }
static struct power_supply *power_supply_get_by_name(const char *name) {
 assert(!strcmp(name,"sbs-0-000b")); if (no_pack) return NULL; refs++; return &gauge;
}
static void power_supply_put(struct power_supply *p) { refs--; }
static void power_supply_changed(struct power_supply *p) { p->events++; }
static int power_supply_get_property(struct power_supply *p, int id, union power_supply_propval *v) {
 if (id==failprop) return -EIO;
 if (id==POWER_SUPPLY_PROP_MODEL_NAME) v->strval=model;
 else if (id==POWER_SUPPLY_PROP_VOLTAGE_MAX_DESIGN) v->intval=design;
 else v->intval=prop[id];
 return 0;
}
static int gpiod_get_value_cansleep(int gpio) { return pin; }
static int regmap_read(int map, int addr, unsigned *v) {
 if (addr==failreg) return -EIO;
 if (addr==0x20 && drop_on_check && !--drop_on_check) pin=0;
 if (addr==0x20 && replug && !--replug) b.acok_edges+=2;
 *v=reg[addr]; return 0;
}
static int regmap_update_bits(int map, int addr, unsigned mask, unsigned v) {
 writes++; assert(addr==4 && !field[CHARGE_CURRENT]);
 if (!skip_cv) reg[addr]=(reg[addr]&~mask)|(v&mask);
 return 0;
}
static int bq25700_field_read(struct bq25700_device *dev, int id) {
 return id==failfield ? -EIO : field[id];
}
static int bq25700_field_write(struct bq25700_device *dev,int id,unsigned v) {
 writes++;
 if (id==WDTWR_ADJ) {
  assert(!field[CHARGE_CURRENT] && v==1); field[id]=v; reg[0]=(reg[0]&~0x6000)|(v<<13);return 0;
 }
 assert((id==INPUT_CURRENT && v<=(unsigned)field[id]) || (id==CHARGE_CURRENT && !v));
 field[id]=v; if (id==INPUT_CURRENT && !stale_dpm) field[INPUT_CURRENT_DPM]=v;
 return 0;
}
static int regmap_field_force_write(int id,unsigned v) {
 assert(id==CHARGE_CURRENT && pin==1 && v && v<=23 && field[INPUT_CURRENT]<=19);
 if (bad_write) return -EIO;
 writes++; field[id]=v; services++; return 0;
}
'''

SBS_STUBS = r'''
#define BATTERY_INITIALIZED 0x80
#define SBS_FLAGS_TI_BQ20ZX5 1
#define i2c_get_clientdata(c) (&chip_stub)
#define sbs_get_ti_battery_presence_and_health(...) (-EINVAL)
#define sbs_bat_needs_calibration(c) false
static struct sbs_info { int flags; } chip_stub;
enum { REG_STATUS, REG_BATTERY_MODE };
static struct { int addr; } sbs_data[]={{0x16},{3}};
static int battery_flags, battery_mode;
static int sbs_read_word_data(struct i2c_client *c, int addr) {
 return addr==0x16 ? battery_flags : battery_mode;
}
'''

TEST = r'''
static int read_health(int flags, int mode) {
 union power_supply_propval value;
 battery_flags=flags; battery_mode=mode;
 int rc=sbs_get_battery_presence_and_health(&client, POWER_SUPPLY_PROP_HEALTH,&value);
 return rc<0 ? rc : value.intval;
}
static void check_sbs(void) {
 assert(read_health(0x80,0)==POWER_SUPPLY_HEALTH_UNKNOWN);
 assert(read_health(0x80,128)==POWER_SUPPLY_HEALTH_CALIBRATION_REQUIRED);
 assert(read_health(0x1080,0)==POWER_SUPPLY_HEALTH_OVERHEAT);
 assert(read_health(0x4080,0)==POWER_SUPPLY_HEALTH_UNSPEC_FAILURE);
 assert(read_health(0x8080,0)==POWER_SUPPLY_HEALTH_UNSPEC_FAILURE);
 assert(read_health(0,0)==-ENODATA && read_health(-EIO,0)==-EIO && read_health(0x80,-EIO)==-EIO);
}
static void init(void) {
 memset(&b,0,sizeof b); memset(field,0,sizeof field); memset(reg,0,sizeof reg);
 model="NB0247-26A589"; design=7600000; board_match=node_match=1; rev=2; writes=replug=0;
 client.addr=0x6b; b.client=&client; b.dev=&dev;
 b.acok=1; b.iin_cap=19; b.sbs_status=b.sc_status=-1; b.supply_charger=&ac;
 b.init_data.ichg=46; b.init_data.max_chg_vol=8696;
 pin=1; failreg=failfield=failprop=-1;
 skip_cv=stale_dpm=drop_on_check=bad_write=no_pack=services=ac.events=gauge.events=0;
 reg[0x2e]=0x6601; reg[0x0a]=0x3ac0; reg[0x0c]=0x1400;
 reg[0]=0x270e; reg[4]=0x21f0; reg[0x20]=0x8000; reg[0x30]=0x0210;
 reg[0x32]=0x02b7; reg[0x34]=0x0030;
 field[INPUT_CURRENT]=field[INPUT_CURRENT_DPM]=40;
 int sample[]={POWER_SUPPLY_STATUS_NOT_CHARGING,1,3,238,8529000,1485000,8640000,0};
 memcpy(prop,sample,sizeof sample);
}
static int ticks;
static void tick(int expected) {
 assert(!b.irq_work.disabled); b.irq_work.delay=0; w603e_sc_work(&b.irq_work);
 assert(!refs && b.irq_work.delay && field[CHARGE_CURRENT]==expected); ticks++;
}
static int get(int p) {
 union power_supply_propval v; assert(!w603e_sc_get(&ac,p,&v)); return v.intval;
}
int main(void) {
 init(); reg[0]=0x070e; field[0]=46;
 assert(!w603e_sc_probe(&b) && writes==2 && !field[0] && reg[0]==0x270e && b.iin_cap==19);
 tick(23); assert(reg[4]==8640 && get(POWER_SUPPLY_PROP_INPUT_CURRENT_LIMIT)==1000000);
 assert(get(POWER_SUPPLY_PROP_CONSTANT_CHARGE_CURRENT)==1472000);
 assert(get(POWER_SUPPLY_PROP_CONSTANT_CHARGE_VOLTAGE)==8640000);
 assert(get(POWER_SUPPLY_PROP_INPUT_VOLTAGE_LIMIT)==18240000);
 assert(get(POWER_SUPPLY_PROP_ONLINE) && get(POWER_SUPPLY_PROP_STATUS)==POWER_SUPPLY_STATUS_NOT_CHARGING);
 tick(23); assert(services==2 && gauge.events==1 && ac.events==1);
 reg[0x20]=0x8400; prop[0]=POWER_SUPPLY_STATUS_CHARGING; tick(23);
 assert(gauge.events==2 && get(POWER_SUPPLY_PROP_STATUS)==POWER_SUPPLY_STATUS_CHARGING);
 for (int i=0;i<5;i++) {
  reg[0x20]=pin=field[0]=0; prop[0]=POWER_SUPPLY_STATUS_DISCHARGING;
  w603e_sc_edge(0,&b); assert(b.irq_work.delay==300); tick(0); assert(!get(POWER_SUPPLY_PROP_ONLINE));
  pin=1; reg[0x20]=0x8000; field[1]=field[2]=65; prop[0]=POWER_SUPPLY_STATUS_NOT_CHARGING;
  w603e_sc_edge(0,&b); assert(b.irq_work.delay==300); tick(23);
 }
 prop[5]=959000; tick(14); prop[5]=0; tick(0); prop[5]=1485000; tick(23);
 prop[0]=POWER_SUPPLY_STATUS_FULL; tick(0); prop[0]=POWER_SUPPLY_STATUS_CHARGING; prop[2]=4; tick(0);
 for (int i=0;i<8;i++) { init(); tick(23); failprop=i; tick(0); }
 int blocked[][2]={{0,0},{1,0},{2,0},{2,1},{3,99},{3,401},{4,6000000},{4,8641000},
                  {5,63999},{5,65535000},{6,0},{6,65535000},{7,2}};
 for (unsigned i=0;i<sizeof blocked/sizeof blocked[0];i++) {
  init(); prop[blocked[i][0]]=blocked[i][1]; tick(0);
 }
 for (int i=0;i<9;i++) { init(); reg[0x20]|=BIT(i); tick(0); }
 int options[][2]={{0,64},{0,0x1000},{0x32,2},{0,1},{0,2},{0,4},{0,32},{0,0x2000},{0x30,0x400},{0x30,0x800},
                   {0x32,0x80},{0x34,0x1000},{0x34,0x8000},{0x20,0x2000}};
 for (unsigned i=0;i<sizeof options/sizeof options[0];i++) {
  init(); reg[options[i][0]]^=options[i][1]; tick(0);
 }
 int addresses[]={0,4,0x0a,0x0c,0x20,0x30,0x32,0x34};
 for (unsigned i=0;i<sizeof addresses/sizeof addresses[0];i++) {
  init(); tick(23); failreg=addresses[i]; tick(0);
 }
 for (int i=0;i<3;i++) { init(); failfield=i; tick(0); }
 init(); no_pack=1; tick(0); init(); stale_dpm=1; tick(0); stale_dpm=0; field[2]=19; tick(23);
 init(); skip_cv=1; tick(0); init(); bad_write=1; tick(0);
 init(); drop_on_check=2; tick(0); assert(!services); init(); drop_on_check=3; tick(0);
 init(); pin=-EIO; tick(0); init(); pin=0; tick(0); init(); reg[0x20]=0; tick(0);
 init(); b.init_data.ichg=10; field[1]=field[2]=9; tick(10); assert(field[1]==9);
 init(); prop[4]=8100000; prop[6]=8300000; tick(23); assert(reg[4]==8296);
 prop[6]=8199000; tick(23); assert(reg[4]==8192);
 assert(!bq25700_pm_suspend(NULL) && b.irq_work.disabled && !field[0]);
 w603e_sc_edge(0,&b); assert(!b.irq_work.delay); prop[5]=0;
 assert(!bq25700_pm_resume(NULL) && b.irq_work.delay==300); tick(0);
 prop[5]=640000; tick(10); failfield=0;
 assert(bq25700_pm_suspend(NULL)==-EIO && !b.irq_work.disabled && b.irq_work.delay);
 for (int i=0;i<7;i++) {
  init();
  switch (i) {
  case 0: reg[0x2e]=0x7840; break;
  case 1: reg[0x2e]=0x6600; break;
  case 2: client.addr=0x21; break;
  case 3: rev=6; break;
  case 4: board_match=0; break;
  case 5: node_match=0; break;
  case 6: failreg=0x2e; break;
  }
  assert(w603e_sc_probe(&b)<0 && !writes);
 }
 init(); failreg=0x2e; tick(0); assert(!writes && b.sc_status==-EIO);
 init(); reg[0x2e]=0x7840; tick(0); assert(!writes && b.sc_status==-ENODEV);
 init(); replug=2; tick(0); assert(!services); tick(23);
 init(); replug=3; tick(0); assert(services==1);
 init(); model="other"; tick(0); model=NULL; tick(0);
 init(); design=11400000; tick(0); design=7600000; tick(23);
 init(); failprop=POWER_SUPPLY_PROP_MODEL_NAME; tick(0);
 init(); failprop=POWER_SUPPLY_PROP_VOLTAGE_MAX_DESIGN; tick(0);
 init(); reg[0x0a]=0x0200; tick(0); reg[0x0a]=0x3fc0; tick(0);
 init(); reg[0x0c]=0x2400; tick(0); reg[0x0c]=0x1800; tick(23);
 init(); reg[0x20]=0x8080; tick(0); reg[0x20]=0x8000; tick(0);
 assert(get(POWER_SUPPLY_PROP_HEALTH)==POWER_SUPPLY_HEALTH_UNSPEC_FAILURE);
 reg[0x20]=pin=0; tick(0); reg[0x20]=0x8000; pin=1; tick(23);
 check_sbs();
 printf("PASS: %d worker samples; probe ID & board gates, SBS alarms, simulated replug, limits, faults, readback, suspend/resume\n",ticks);
}
'''


def main():
    kernel = Path(sys.argv[1] if len(sys.argv) > 1 else '/root/work/rk612/kernel')
    patch = Path(__file__).resolve().parents[1] / 'patches/linux-6.12-w603e-bq-sbs.patch'
    with tempfile.TemporaryDirectory() as t:
        root = Path(t)
        for name in ('drivers/power/supply/bq25700_charger.c', 'drivers/power/supply/sbs-battery.c',
                     'arch/arm64/boot/dts/rockchip/rk3568-w603e-linux.dts'):
            (root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(kernel / name, root / name)
        subprocess.run(['git', 'apply', str(patch)], cwd=root, check=True)
        driver = (root / 'drivers/power/supply/bq25700_charger.c').read_text()
        policy = driver[driver.index('#define SC8886_AC'):driver.index('static enum power_supply_property w603e_sc_props')]
        pm = driver[driver.index('static int bq25700_pm_suspend'):driver.index('#endif', driver.index('static int bq25700_pm_resume'))]
        probe = driver[driver.index('static int w603e_sc_probe'):driver.index('static int bq25700_probe')]
        sbs = (root / 'drivers/power/supply/sbs-battery.c').read_text()
        health = sbs[sbs.index('static int sbs_get_battery_presence_and_health'):sbs.index('static int sbs_get_battery_property')]
        (root / 'test.c').write_text(STUBS + policy + probe + pm + SBS_STUBS + health + TEST)
        subprocess.run(['cc', '-std=gnu11', '-Wall', '-Werror', '-fsanitize=undefined',
                        '-fno-sanitize-recover=all', 'test.c', '-o', 'test'], cwd=root, check=True)
        subprocess.run(['./test'], cwd=root, check=True)


if __name__ == '__main__':
    main()
