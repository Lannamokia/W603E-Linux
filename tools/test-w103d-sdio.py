#!/usr/bin/env python3
"""Exercise patched W603E SDIO C paths with a mock host, never a live card.

Arguments: patched kernel source (or staged drivers/), W103D test_rx_enhance.py.
"""
from pathlib import Path
import subprocess
import sys
import tempfile


def replace_once(text, before, after):
    if text.count(before) != 1:
        raise RuntimeError('W103D test fixture changed: ' + before)
    return text.replace(before, after)


def rx_test(driver, fixture, tmp):
    # Reuse the project's actual fake FIFO, IRQ snapshots and TX quota tests.
    src = fixture.read_text()
    src = replace_once(src, "Path(__file__).resolve().parents[1] / 'mt7663s'", f'Path({str(driver)!r})')
    src = replace_once(src, 'int unused;', 'u8 bytes[4096];')
    src = replace_once(src, 'struct mt7663s_w103d_intr_state {',
                       'struct mt7663s_w103d_intr_state { void *rx_bounce;')
    src = replace_once(src, 'if (fault) return -EIO;',
                       'if (fault) return fault==2 ? -ETIMEDOUT : -EIO;')
    src = replace_once(src, '        code = prelude', r"""        code = prelude + r'''
#define GFP_NOWAIT 1
#define __GFP_COMP 2
#define __GFP_NOWARN 4
#define SZ_64K 65536
static u8 reserve[SZ_64K];
static struct sk_buff copies[16];
static int copies_used, fail_skb, sleeps;
static unsigned long rx_bounce_reads, rx_bounce_drops;
static struct page *alloc_pages(int flags,int order) {
    assert(flags==(GFP_NOWAIT|__GFP_COMP|__GFP_NOWARN));
    return __dev_alloc_pages(flags, order);
}
static void usleep_range(int lo,int hi) { assert(!claims); sleeps++; }
static struct sk_buff *alloc_skb(int len,int flags) {
    if (fail_skb) return NULL;
    assert(copies_used<16 && len<=4096);
    return &copies[copies_used++];
}
static void skb_put_data(struct sk_buff *skb,void *data,int len) { memcpy(skb->bytes,data,len); }
'''
        code += function('mt7663s_w103d.c', 'mt7663s_w103d_rx_bounce')""")
    src = replace_once(src, '    puts("native RX enhance:', r'''    assert(sleeps==1);
    reset(); memset(&tail,0,sizeof(tail)); state.rx_bounce=reserve;
    assert(mt7663s_w103d_rx_bounce(&dev,65537)==NULL);
    packet_view(&initial,0,16,4080); prepare(0,0,16,4080,&tail);
    for (int j=0;j<16;j++) wire[0][4084*j+4079]=j+1;
    alloc_failure=1;
    assert(mt76s_rx_handler(&dev)==16 && claims==0 && reads==1 && last_len==65536);
    assert(!saved && copies_used==16 && rx_bounce_reads==1 && !rx_bounce_drops);
    memset(reserve,0xab,sizeof(reserve));
    for (int j=0;j<16;j++) assert(dev.q_rx[0].entry[j].skb->bytes[4079]==j+1);
    reset(); state.rx_bounce=reserve; alloc_failure=1; fail_skb=1;
    packet_view(&initial,0,1,1536); prepare(0,0,1,1536,&tail);
    assert(mt76s_rx_handler(&dev)==1 && reads==1 && !dev.q_rx[0].queued && rx_bounce_drops==1);
    reset(); state.rx_bounce=reserve; alloc_failure=1; fault=2;
    packet_view(&initial,0,1,1536);
    assert(mt76s_rx_handler(&dev)==-ETIMEDOUT && claims==0 && reads==1 && !saved);
    reset(); state.rx_bounce=reserve; alloc_failure=1; packet_view(&initial,0,1,256);
    wire[0][prepare(0,0,1,256,&tail)]=1;
    assert(mt76s_rx_handler(&dev)==-EPROTO && claims==0 && reads==1 && !saved);
    reset(); state.rx_bounce=reserve; packet_view(&initial,1,1,256); prepare(0,1,1,256,&tail);
    assert(mt76s_rx_handler(&dev)==1 && dev.q_rx[1].entry[0].skb==&fake_skb);
    assert(claims==0 && rx_bounce_reads==4 && sleeps==1);
    puts("W603E reserve: 64K, lifetime, drop, timeout, trailer, normal RX1 passed");
    puts("native RX enhance:''')
    test = tmp / 'rx.py'
    test.write_text(src)
    subprocess.run([sys.executable, str(test)], check=True, timeout=45)


def extract(src, heading):
    start = src.index(heading)
    return src[start:src.index('\n}', start)+2] + '\n'


def check_c(tmp, name, src):
    path = tmp / (name + '.c')
    path.write_text(src)
    binary = tmp / name
    subprocess.run(['gcc', '-std=gnu11', '-Wall', '-Werror', '-fsanitize=address,undefined',
                    '-fno-omit-frame-pointer', '-no-pie', str(path), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], timeout=10, check=True)


BT_MOCK = r'''
#include <assert.h>
#include <stdbool.h>
#include <errno.h>
#include <stdio.h>
#include <limits.h>
typedef unsigned int u32;
struct work_struct { int unused; };
struct sk_buff { int unused; };
struct func { int irq_handler; } f={1};
struct chip { int chipid; } c={0x7663};
struct hci { struct { int err_tx,err_rx; } stat; } h;
struct btmtksdio_dev { struct func *func; struct chip *data; struct hci *hdev;
    int dev,tx_state,txq; } mock={&f,&c,&h};
#define container_of(...) (&mock)
#define unlikely(x) (x)
#define HZ 250
#define time_before(a,b) ((long)((a)-(b))<0)
#define MTK_REG_CHLPCR 1
#define MTK_REG_CHISR 2
#define MTK_REG_CRPLR 3
#define MTK_REG_PH2DSM0R 4
#define PH2DSM0R_DRIVER_OWN 1
#define C_INT_EN_SET 1
#define C_INT_EN_CLR 2
#define FW_OWN_BACK_INT 1
#define RX_DONE_INT 2
#define TX_EMPTY 4
#define TX_FIFO_OVERFLOW 256
#define INT_MASK 65535
#define FW_MAILBOX_INT (1u<<15)
#define RX_PKT_LEN 0xffff0000u
#define BTMTKSDIO_HW_TX_READY 1
#define test_bit(b,p) (*(p)&(b))
#define set_bit(b,p) (*(p)|=(b))
#define bt_dev_dbg(...) ((void)0)
#define bt_dev_warn(...) ((void)0)
#define dev_err_ratelimited(...) (++errors)
#define dev_warn_ratelimited(...) (++warns)
#define read_poll_timeout(op,val,cond,a,b,c,...) ({ val=op(__VA_ARGS__); (cond) ? 0 : -ETIMEDOUT; })
static int claims,refs,mode,acks,reads,restores,errors,warns,rx,tx;
static unsigned long jiffies;
static struct sk_buff packet;
static int pm_runtime_get_sync(int dev) { refs++; return mode==1?-EIO:mode==2?-EACCES:0; }
static int pm_runtime_enabled(int dev) { return mode!=2; }
static void pm_runtime_put_noidle(int dev) { refs--; }
static void pm_runtime_mark_last_busy(int dev) { assert(!claims); }
static void pm_runtime_put_autosuspend(int dev) { refs--; }
static void sdio_claim_host(struct func *f) { assert(!claims); claims++; }
static void sdio_release_host(struct func *f) { assert(claims==1); claims--; }
static u32 sdio_readl(struct func *f,int reg,int *err) {
    assert(claims && err); *err=0;
    if (reg==MTK_REG_CRPLR) { if(mode==5)*err=-ETIMEDOUT; return 32u<<16; }
    assert(++reads<20); jiffies+=HZ;
    if(mode==3){*err=-ETIMEDOUT;return ~0u;}
    if(mode==6)return FW_OWN_BACK_INT;
    return reads==1 ? RX_DONE_INT|TX_EMPTY : 0;
}
static void sdio_writel(struct func *f,u32 val,int reg,int *err) {
    assert(claims && err); *err=0;
    if(reg==MTK_REG_CHISR){assert(val!=~0u);acks++; if(mode==4)*err=-ETIMEDOUT;}
    if(reg==MTK_REG_CHLPCR && val==C_INT_EN_SET){restores++; if(mode==7)*err=-ETIMEDOUT;}
    if(reg==MTK_REG_CHLPCR && val==C_INT_EN_CLR && mode==8)*err=-ETIMEDOUT;
}
static struct sk_buff *skb_dequeue(int *q) { return tx?NULL:&packet; }
static void skb_queue_head(int *q,struct sk_buff *p) { assert(0); }
static int btmtksdio_tx_packet(struct btmtksdio_dev *b,struct sk_buff *p) { tx++; return 0; }
static int btmtksdio_rx_packet(struct btmtksdio_dev *b,u32 len) { assert(len==32);rx++;return 0; }
'''
BT_MAIN = r'''
int main(void) {
    for(mode=0;mode<=8;mode++) {
        refs=claims=reads=acks=restores=errors=warns=rx=tx=mock.tx_state=0;
        jiffies=ULONG_MAX-2*HZ;
        btmtksdio_txrx_work(NULL);
        assert(!refs && !claims && restores==(mode!=1));
        if(mode==1 || mode==8) assert(!reads);
        if(mode==3) assert(reads==1 && !acks && !rx && !tx);
        if(mode==4) assert(acks==1 && !rx && !tx);
        if(mode==5) assert(!rx && reads==1);
        if(mode==6) assert(reads==5 && warns==1);
        if(mode==0 || mode==2 || mode==7) assert(rx==1 && tx==1 && reads==2);
        assert(errors==(mode!=0 && mode!=2 && mode!=6));
    }
    mode=3; claims=1; assert(btmtksdio_poll_own(&mock,1,1,true)==-ETIMEDOUT);
    puts("BT: setup, PM, read/ack, length, deadline+wrap, IRQ, ownership passed");
}
'''

MAIL_MOCK = r'''
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <errno.h>
typedef unsigned int u32;
struct sdio_func { int dummy; } func;
struct mt76_dev { struct { struct sdio_func *func; int txrx_worker; } sdio; } dev={{&func}};
#define MCR_WHLPCR 0
#define MCR_H2DSM0R 1
#define MCR_D2HRM1R 2
#define MCR_WSICR 3
#define MCR_H2DSM1R 4
#define WHLPCR_INT_EN_SET 1
#define WHLPCR_INT_EN_CLR 2
#define H2D_SW_INT_READ 16
#define H2D_SW_INT_WRITE 17
#define mt7663s_w103d_is_internal_mac_reg(x) false
#define dev_err_ratelimited(...) ((void)0)
#define mt76_worker_schedule(w) ((void)0)
static int mode,claimed,clears,restores,backoffs;
static void sdio_claim_host(struct sdio_func *f) { assert(!claimed);claimed++; }
static void sdio_release_host(struct sdio_func *f) { assert(claimed);claimed--; }
static u32 sdio_readb(struct sdio_func *f,int r,int *err) {
    *err=mode==1?-ETIMEDOUT:0; return *err?255:mode==2?0:1;
}
static void sdio_writeb(struct sdio_func *f,u32 v,int r,int *err) {
    assert(claimed && (v==1 || v==2)); *err=0; if(v==1)restores++;else clears++;
}
static void sdio_writel(struct sdio_func *f,u32 v,int r,int *err) { *err=mode==3?-ETIMEDOUT:0; }
static u32 sdio_readl(struct sdio_func *f,int r,int *err) { *err=0;return r==1?42:23; }
static int mt7663s_w103d_wait_mailbox(struct mt76_dev *m,int cmd,bool *wake) {return 0;}
static void mt7663s_w103d_mailbox_backoff(struct mt76_dev *m) {assert(!claimed);backoffs++;}
'''
MAIL_MAIN = r'''
int main(void) {
    for(mode=0;mode<4;mode++) {
        clears=restores=backoffs=0;
        u32 result=mt7663s_w103d_reg_rr(&dev,42);
        mt7663s_w103d_reg_wr(&dev,42,23);
        assert(!claimed && clears==(mode==1?0:2));
        assert(restores==((mode==0 || mode==3)?2:0));
        assert(backoffs==((mode==1 || mode==3)?2:0));
        assert(result==((mode==1 || mode==3)?~0u:23));
    }
    puts("WiFi mailbox: failed read never written back, IRQ state and release passed");
}
'''

if __name__ == '__main__':
    src = Path(sys.argv[1]).resolve() / 'drivers'
    mt = src / 'net/wireless/mediatek/mt76/mt7663s'
    bt = (src / 'bluetooth/btmtksdio.c').read_text()
    mail = (mt / 'mt7663s_w103d.c').read_text()
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        check_c(tmp, 'bt', BT_MOCK + extract(bt, 'static int btmtksdio_poll_own(')
                + extract(bt, 'static void btmtksdio_txrx_work(') + BT_MAIN)
        check_c(tmp, 'mail', MAIL_MOCK + extract(mail, 'static void mt7663s_w103d_enable_irq(')
                + extract(mail, 'u32 mt7663s_w103d_reg_rr(')
                + extract(mail, 'void mt7663s_w103d_reg_wr(') + MAIL_MAIN)
        rx_test(mt, Path(sys.argv[2]), tmp)
