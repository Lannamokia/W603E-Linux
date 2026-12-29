// Minimal AArch64 Linux EC updater replicating the protocol of zte_ec_update_tool.
// Writes only the 0x0000..0xDFFF image window; verifies every erased block and
// checks the first 16 bytes of the boot block (0xE000) are unchanged before reset.
// No libc: small enough for UART/base64 deployment into the initramfs.

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long u64;
typedef long s64;

#define SYS_openat 56
#define SYS_close 57
#define SYS_read 63
#define SYS_write 64
#define SYS_ioctl 29
#define SYS_nanosleep 101
#define SYS_exit 93
#define AT_FDCWD (-100)
#define O_RDONLY 0
#define O_RDWR 2
#define I2C_SLAVE 0x0703
#define I2C_RDWR 0x0707
#define I2C_M_RD 1
#define I2C_ADDR 0x5b
#define IMAGE_SIZE 0xe000
#define BLOCK_SIZE 0x400
#define READ_SIZE 0x100

struct i2c_msg { u16 addr; u16 flags; u16 len; u16 pad; u8 *buf; };
struct i2c_rdwr_ioctl_data { struct i2c_msg *msgs; u32 nmsgs; u32 pad; };
struct timespec64 { s64 sec; s64 nsec; };

static long sc6(long n, long a, long b, long c, long d, long e, long f)
{
    register long x0 asm("x0") = a;
    register long x1 asm("x1") = b;
    register long x2 asm("x2") = c;
    register long x3 asm("x3") = d;
    register long x4 asm("x4") = e;
    register long x5 asm("x5") = f;
    register long x8 asm("x8") = n;
    asm volatile("svc 0" : "+r"(x0) : "r"(x1), "r"(x2), "r"(x3), "r"(x4), "r"(x5), "r"(x8) : "memory");
    return x0;
}
static long sys_open(const char *p, int flags) { return sc6(SYS_openat, AT_FDCWD, (long)p, flags, 0, 0, 0); }
static long sys_read(int fd, void *p, u64 n) { return sc6(SYS_read, fd, (long)p, n, 0, 0, 0); }
static long sys_write(int fd, const void *p, u64 n) { return sc6(SYS_write, fd, (long)p, n, 0, 0, 0); }
static long sys_ioctl(int fd, unsigned long req, long arg) { return sc6(SYS_ioctl, fd, req, arg, 0, 0, 0); }
static void sleep_ms(u32 ms)
{
    struct timespec64 t;
    t.sec = ms / 1000;
    t.nsec = (s64)(ms % 1000) * 1000000;
    sc6(SYS_nanosleep, (long)&t, 0, 0, 0, 0, 0);
}
static u32 slen(const char *s) { u32 n=0; while (s[n]) n++; return n; }
static void puts(const char *s) { sys_write(1, s, slen(s)); }
static void puthex2(u8 x)
{
    const char *h="0123456789abcdef"; char b[3]; b[0]=h[x>>4]; b[1]=h[x&15]; b[2]=0;
    puts(b);
}
static void puthex6(u32 x)
{
    puthex2((u8)(x>>16)); puthex2((u8)(x>>8)); puthex2((u8)x);
}
static void putdec(u32 x)
{
    char b[12]; u32 n=0; if (!x) { puts("0"); return; }
    while (x && n<sizeof(b)) { b[n++]=(char)('0'+x%10); x/=10; }
    while (n) { char c=b[--n]; sys_write(1,&c,1); }
}
static int same(const u8 *a, const u8 *b, u32 n) { for(u32 i=0;i<n;i++) if(a[i]!=b[i]) return 0; return 1; }
static int contains(const u8 *p, u32 n, const char *q)
{
    u32 m=slen(q); if(m>n) return 0;
    for(u32 i=0;i+m<=n;i++){u32 j=0;while(j<m&&p[i+j]==(u8)q[j])j++;if(j==m)return 1;} return 0;
}
static void fail(const char *what, long rc)
{
    puts("ERROR: "); puts(what); puts(" rc=");
    if(rc<0){puts("-");putdec((u32)(-rc));}else putdec((u32)rc);
    puts("\n");
}

static int i2cfd=-1;
static u8 image[0x10000]; // BSS zero-fill mirrors the original 64KB fread buffer.
static u8 boot_before[16];
static long transfer(struct i2c_msg *m, u32 n)
{
    struct i2c_rdwr_ioctl_data x; x.msgs=m; x.nmsgs=n; x.pad=0;
    long r=sys_ioctl(i2cfd,I2C_RDWR,(long)&x);
    if(r<0) return r;
    return r==(long)n ? 0 : -5;
}
static long write_bytes(const u8 *p, u32 n)
{
    struct i2c_msg m; m.addr=I2C_ADDR; m.flags=0; m.len=(u16)n; m.pad=0; m.buf=(u8*)p;
    return transfer(&m,1);
}
static long write_read(const u8 *w,u32 wn,u8 *r,u32 rn)
{
    struct i2c_msg m[2];
    m[0].addr=I2C_ADDR;m[0].flags=0;m[0].len=(u16)wn;m[0].pad=0;m[0].buf=(u8*)w;
    m[1].addr=I2C_ADDR;m[1].flags=I2C_M_RD;m[1].len=(u16)rn;m[1].pad=0;m[1].buf=r;
    return transfer(m,2);
}
static long read_bytes(u8 *r,u32 rn)
{
    struct i2c_msg m; m.addr=I2C_ADDR;m.flags=I2C_M_RD;m.len=(u16)rn;m.pad=0;m.buf=r;
    return transfer(&m,1);
}
static long pre_read(u8 cmd,u8 *out,u32 n)
{
    u8 start=0x17, w[2]={0x18,cmd}; long r=write_bytes(&start,1); if(r<0)return r;
    return write_read(w,2,out,n);
}
static long pre_write(u8 cmd,const u8 *data,u32 n,int with_status)
{
    u8 start=0x17, w[258], reply[3]; long r;
    if(n>256)return -22;
    r=write_bytes(&start,1);if(r<0)return r;
    w[0]=0x18;w[1]=cmd;for(u32 i=0;i<n;i++)w[i+2]=data[i];
    r=write_bytes(w,n+2);if(r<0)return r;
    if(with_status){r=write_bytes(&start,1);if(r<0)return r;r=write_read(&start,1,reply,3);if(r<0)return r;}
    return 0;
}
static long status_read(u8 st[2]) { return pre_read(0x05,st,2); }
static long wait_set(u8 mask,u32 attempts)
{
    u8 st[2]; for(u32 i=0;i<attempts;i++){long r=status_read(st);if(r<0)return r;if(st[1]&mask)return 0;sleep_ms(10);}return -110;
}
static long wait_clear(u8 mask,u32 attempts)
{
    u8 st[2]; for(u32 i=0;i<attempts;i++){long r=status_read(st);if(r<0)return r;if(!(st[1]&mask))return 0;sleep_ms(10);}return -110;
}
static long flash_read(u32 addr,u8 *out,u32 n)
{
    u8 start=0x17,w[6];long r;
    if(n>READ_SIZE||addr>0xffffff)return -22;
    r=write_bytes(&start,1);if(r<0)return r;
    w[0]=0x18;w[1]=0x0b;w[2]=(u8)(addr>>16);w[3]=(u8)(addr>>8);w[4]=(u8)addr;w[5]=0;
    r=write_bytes(w,6);if(r<0)return r;
    return read_bytes(out,n);
}
static long read_block(u32 addr,u8 *out)
{
    for(u32 i=0;i<BLOCK_SIZE;i+=READ_SIZE){long r=flash_read(addr+i,out+i,READ_SIZE);if(r<0)return r;}
    return 0;
}
static long erase_block(u32 addr)
{
    u8 a[3];long r=pre_write(0x06,0,0,0);if(r<0)return r;
    r=wait_set(0x02,1000);if(r<0)return r;
    a[0]=(u8)(addr>>16);a[1]=(u8)(addr>>8);a[2]=(u8)addr;
    r=pre_write(0xd7,a,3,0);if(r<0)return r;
    r=wait_clear(0x80,5000);if(r<0)return r;
    r=wait_clear(0x80,5000);if(r<0)return r;
    return pre_write(0x04,0,0,0);
}
static long program_block(u32 addr,const u8 *src)
{
    u8 p[5],raw[1024];long r;
    r=pre_write(0x06,0,0,0);if(r<0)return r;
    r=wait_set(0x02,1000);if(r<0)return r;
    p[0]=(u8)(addr>>16);p[1]=(u8)(addr>>8);p[2]=(u8)addr;p[3]=src[0];p[4]=src[1];
    r=pre_write(0xad,p,5,1);if(r<0)return r;
    // Exact raw transfer shape from IDA: source+1, length 1024, source[1]=0xAD.
    // Thus wire bytes are AD followed by source[2..1024]. The final two image
    // blocks are all-FF and intentionally not programmed, avoiding any read past 0xDFFF.
    raw[0]=0xad;for(u32 i=1;i<1024;i++)raw[i]=src[i+1];
    r=write_bytes(raw,sizeof(raw));if(r<0)return r;
    return pre_write(0x04,0,0,0);
}
static long verify_block(u32 addr,const u8 *expected)
{
    static u8 got[BLOCK_SIZE];long r=read_block(addr,got);if(r<0)return r;
    if(!same(got,expected,BLOCK_SIZE)){
        u32 i=0;while(i<BLOCK_SIZE&&got[i]==expected[i])i++;
        puts("VERIFY_FAIL addr=0x");puthex6(addr);puts(" index=0x");puthex6(i);puts(" got=");puthex2(got[i]);puts(" expected=");puthex2(expected[i]);puts("\n");return -74;
    }
    return 0;
}
static long read_image(const char *path)
{
    long fd=sys_open(path,O_RDONLY);if(fd<0)return fd;u32 done=0;
    while(done<IMAGE_SIZE){long n=sys_read((int)fd,image+done,IMAGE_SIZE-done);if(n<=0){sc6(SYS_close,fd,0,0,0,0,0);return n<0?n:-61;}done+=(u32)n;}
    u8 extra;long n=sys_read((int)fd,&extra,1);sc6(SYS_close,fd,0,0,0,0,0);
    if(n!=0)return -90;
    if(!contains(image+0x3100,0x100,"Firmware Version : 20240301"))return -22;
    if(!contains(image+0x40,0x40,"IT891x-Dock-v2.4"))return -22;
    return 0;
}
static long connect_i2c(void)
{
    i2cfd=(int)sys_open("/dev/i2c-2",O_RDWR);if(i2cfd<0)return i2cfd;
    long r=sys_ioctl(i2cfd,I2C_SLAVE,I2C_ADDR);if(r<0)return r;return 0;
}
static long probe(void)
{
    u8 x=0,id[3];long r;
    r=pre_read(0x9f,id,3);if(r<0)return r;
    puts("FLASH_ID=");puthex2(id[0]);puts(" ");puthex2(id[1]);puts(" ");puthex2(id[2]);puts("\n");
    if(((u8)(id[0]&id[1])!=0xff)||id[2]!=0xfe)return -19;
    r=write_bytes((const u8[]){0x10,0x1c,0x5e},3);if(r<0)return r;
    r=pre_read(0x11,&x,1);if(r<0)return r;
    puts("XDATA_1C5E=");puthex2(x);puts("\n");if(!(x&0x02))return -19;
    return flash_read(0xe000,boot_before,sizeof(boot_before));
}
static long do_flash(void)
{
    long r;u8 ef=0xef,check[16];
    puts("ENTER_FLASH_MODE\n");r=write_bytes(&ef,1);if(r<0)return r;sleep_ms(20);
    r=probe();if(r<0)return r;
    puts("IMAGE_OK size=57344 version=20240301\n");
    for(u32 addr=0;addr<IMAGE_SIZE;addr+=BLOCK_SIZE){
        puts("ERASE 0x");puthex6(addr);puts("\n");r=erase_block(addr);if(r<0)return r;
        // Match the vendor's 4KB look-ahead skip rule, clipped at the 0xE000 image boundary.
        u32 end=addr+0x1000;if(end>IMAGE_SIZE)end=IMAGE_SIZE;int needs_program=0;
        for(u32 i=addr;i<end;i++)if(image[i]!=0xff){needs_program=1;break;}
        if(needs_program){
            puts("PROGRAM 0x");puthex6(addr);puts("\n");r=program_block(addr,image+addr);if(r<0)return r;
            r=verify_block(addr,image+addr);if(r<0)return r;
            puts("VERIFY_OK 0x");puthex6(addr);puts("\n");
        } else {
            r=verify_block(addr,image+addr);if(r<0)return r;
            puts("ERASE_VERIFY_OK 0x");puthex6(addr);puts("\n");
        }
    }
    puts("FULL_RANGE_VERIFY_BEGIN\n");
    for(u32 addr=0;addr<IMAGE_SIZE;addr+=BLOCK_SIZE){r=verify_block(addr,image+addr);if(r<0)return r;}
    puts("FULL_RANGE_VERIFY_OK 0x000000-0x00DFFF\n");
    r=flash_read(0xe000,check,sizeof(check));if(r<0)return r;
    if(!same(check,boot_before,sizeof(check))){puts("BOOT_PREFIX_CHANGED at 0x00E000; refusing reset\n");return -74;}
    puts("BOOT_PREFIX_UNCHANGED\nRESET2 5A A5\n");
    return write_bytes((const u8[]){0x5a,0xa5},2);
}
int main(int argc,char **argv)
{
    int flash=0;const char *path=0;
    if(argc==3&&argv[1][0]=='-'&&argv[1][1]=='-'&&argv[1][2]=='f') {flash=1;path=argv[2];}
    else if(argc==2&&argv[1][0]=='-'&&argv[1][1]=='-'&&argv[1][2]=='c') flash=0;
    else {puts("usage: ecflash --check | ecflash --flash <dock.bin>\n");return 2;}
    if(flash){long r=read_image(path);if(r<0){fail("image validation",r);return 2;}}
    long r=connect_i2c();if(r<0){fail("open /dev/i2c-2 or set 0x5b",r);return 3;}
    if(flash)r=do_flash();else r=probe();
    if(r<0){fail(flash?"update stopped":"probe failed",r);return 4;}
    puts(flash?"UPDATE_COMPLETE_RESET_SENT\n":"PREFLIGHT_OK\n");
    sc6(SYS_close,i2cfd,0,0,0,0,0);return 0;
}
__asm__(".global _start\n_start:\n ldr x0, [sp]\n add x1, sp, #8\n bl main\n mov x8, #93\n svc #0\n");