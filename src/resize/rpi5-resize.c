/*
 * rpi5-resize — extend the userdata partition to the end of the SD card and grow
 * its ext4 filesystem, once, on the device's first boot.
 *
 * The whole-card image is built for the card's smallest useful size: p3 covers
 * a 512 MiB placeholder filesystem, and the image ends there.  A bigger card has
 * space beyond the image's last sector, outside every partition.  This program
 * runs from init at the early-fs trigger, before /data is mounted, and does the
 * three steps the image cannot do at build time:
 *
 *   1. rewrite p3's entry in the MBR so its last LBA is the card's last sector,
 *   2. tell the running kernel the new size with BLKPG_RESIZE_PARTITION, so
 *      /dev/block/mmcblk0p3 reports the card's size without a reboot,
 *   3. grow the ext4 filesystem offline with the platform's resize2fs.
 *
 * The table is MBR, not GPT: a GPT carries a backup header at the card's last
 * sector, and a small image written to a bigger card has that header in the
 * middle of the card.  The kernel rejects such a table and then has no
 * partitions at all, so Android never starts and this helper never runs.  An
 * MBR has no backup header and stays valid on any card.
 *
 * Nothing is mounted on p3 when this runs, so the filesystem grows offline and
 * no reboot is needed.  The program is idempotent: it reads the ext4 superblock
 * of p3 and leaves a card alone when the filesystem already fills the partition.
 * A boot that rewrote the table but did not finish the filesystem is retried,
 * because the table and the filesystem are two separate steps.
 *
 * It runs as the rpi5_resize service through exec_start, in the vendor domain
 * sepolicy/rpi5_resize.te defines, so the image runs SELinux enforcing.
 * Failures are logged and never block the boot: a card that cannot grow still
 * mounts /data.
 */

#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <linux/blkpg.h>
#include <linux/fs.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#define SECTOR 512
#define MBR_TABLE_OFFSET 446
#define MBR_ENTRY_SIZE 16
#define MBR_ENTRIES 4
#define MBR_USERDATA_ENTRY 2 /* p3 */
#define MBR_EXTENDED 0x05
#define MBR_EXTENDED_LBA 0x0F
#define MBR_PROTECTIVE 0xEE
#define MAX_LBA 0xFFFFFFFFULL
#define USERDATA_PARTNO 3
#define DISK_NODE "/dev/block/mmcblk0"
#define USERDATA_NODE "/dev/block/mmcblk0p3"
#define RESIZE2FS "/system/bin/resize2fs"

#define MIB (1024ULL * 1024ULL)

/* The kernel's bdev_resize_partition() refuses a start that differs from the
 * partition's own start, so the ioctl needs the values the table holds. */
static uint64_t userdata_first_lba;
static uint64_t userdata_last_lba;

static int kmsg_fd = -1;

static void logmsg(const char *format, ...) {
    char line[512];
    va_list args;
    va_start(args, format);
    int length = vsnprintf(line, sizeof(line), format, args);
    va_end(args);
    if (length < 0) return;
    fprintf(stderr, "rpi5-resize: %s\n", line);
    /* init starts this as a service, so stderr is /dev/null on the device.  The
     * kernel log is the only place a failed resize can leave evidence. */
    if (kmsg_fd < 0) kmsg_fd = open("/dev/kmsg", O_WRONLY | O_CLOEXEC);
    if (kmsg_fd >= 0) {
        char record[600];
        int size = snprintf(record, sizeof(record), "<13>rpi5-resize: %s\n", line);
        if (size > 0 && write(kmsg_fd, record, (size_t)size) < 0) {
            /* the kernel log is best effort, stderr already has the line */
        }
    }
}

/* The image runs SELinux enforcing.  Say so in the kernel log, so a boot test
 * can tell an enforcing image from a permissive one without a shell. */
static void log_selinux_mode(void) {
    char mode[8];
    int fd = open("/sys/fs/selinux/enforce", O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        logmsg("cannot read the SELinux mode: %s", strerror(errno));
        return;
    }
    ssize_t got = read(fd, mode, sizeof(mode) - 1);
    int read_errno = errno;
    close(fd);
    if (got <= 0) {
        logmsg("cannot read the SELinux mode: %s", strerror(read_errno));
        return;
    }
    mode[got] = '\0';
    logmsg("SELinux is %s", mode[0] == '1' ? "enforcing" : "permissive");
}

static int read_at(int fd, void *buffer, size_t bytes, off_t offset) {
    unsigned char *cursor = buffer;
    size_t done = 0;
    while (done < bytes) {
        ssize_t got = pread(fd, cursor + done, bytes - done, offset + (off_t)done);
        if (got < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (got == 0) return -1;
        done += (size_t)got;
    }
    return 0;
}

static int write_at(int fd, const void *buffer, size_t bytes, off_t offset) {
    const unsigned char *cursor = buffer;
    size_t done = 0;
    while (done < bytes) {
        ssize_t put = pwrite(fd, cursor + done, bytes - done, offset + (off_t)done);
        if (put < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        done += (size_t)put;
    }
    return 0;
}

static uint32_t read_le32(const unsigned char *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
           ((uint32_t)p[3] << 24);
}

static void write_le32(unsigned char *p, uint32_t value) {
    p[0] = (unsigned char)(value & 0xFF);
    p[1] = (unsigned char)((value >> 8) & 0xFF);
    p[2] = (unsigned char)((value >> 16) & 0xFF);
    p[3] = (unsigned char)((value >> 24) & 0xFF);
}

struct options {
    const char *disk;
    const char *node;
    const char *resize2fs;
    int table_only;
    int dry_run;
};

static int measure_sectors(int fd, const struct options *options, uint64_t *sectors) {
    off_t end = lseek(fd, 0, SEEK_END);
    if (end < 0) {
        logmsg("cannot measure %s: %s", options->disk, strerror(errno));
        return -1;
    }
    if (end == 0 || end % SECTOR) {
        logmsg("%s reports %lld bytes, not a whole number of sectors",
               options->disk, (long long)end);
        return -1;
    }
    *sectors = (uint64_t)end / SECTOR;
    return 0;
}

static int run_resize2fs(const char *path, const char *node) {
    pid_t child = fork();
    if (child < 0) {
        logmsg("cannot start resize2fs: %s", strerror(errno));
        return -1;
    }
    if (child == 0) {
        execl(path, path, "-f", node, (char *)NULL);
        fprintf(stderr, "rpi5-resize: cannot run %s: %s\n", path, strerror(errno));
        _exit(127);
    }
    int status = 0;
    while (waitpid(child, &status, 0) < 0) {
        if (errno != EINTR) {
            logmsg("cannot wait for resize2fs: %s", strerror(errno));
            return -1;
        }
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        logmsg("resize2fs failed (status %d)", status);
        return -1;
    }
    return 0;
}

/* The ext4 superblock is 1024 bytes at offset 1024 of the filesystem.  Read it
 * from the disk so the decision does not depend on the partition node: at
 * early-fs the filesystem is offline, and a table that is already grown does
 * not mean the filesystem is. */
static int filesystem_bytes(int fd, uint64_t first_lba, uint64_t *bytes,
                            uint32_t *block_size) {
    unsigned char superblock[1024];
    if (read_at(fd, superblock, sizeof(superblock),
                (off_t)(first_lba * SECTOR) + 1024) < 0) {
        return -1;
    }
    uint16_t magic = (uint16_t)(superblock[56] | ((uint16_t)superblock[57] << 8));
    if (magic != 0xEF53) return -1;
    uint32_t log_block_size = read_le32(superblock + 24);
    if (log_block_size > 6) return -1;
    uint32_t size = 1024U << log_block_size;
    uint64_t blocks = read_le32(superblock + 4);
    if (read_le32(superblock + 96) & 0x80U) { /* INCOMPAT_64BIT */
        blocks |= (uint64_t)read_le32(superblock + 0x150) << 32;
    }
    if (blocks == 0) return -1;
    *block_size = size;
    *bytes = blocks * (uint64_t)size;
    return 0;
}

static int extend_table(const struct options *options, int fd, uint64_t sectors,
                        int *changed) {
    unsigned char mbr[SECTOR];

    *changed = 0;
    if (sectors < 2049) {
        logmsg("the disk is too small for a partition table");
        return -1;
    }
    if (read_at(fd, mbr, SECTOR, 0) < 0) {
        logmsg("cannot read the MBR");
        return -1;
    }
    if (mbr[510] != 0x55 || mbr[511] != 0xAA) {
        logmsg("the disk has no MBR signature");
        return -1;
    }

    unsigned char *entry = mbr + MBR_TABLE_OFFSET + MBR_USERDATA_ENTRY * MBR_ENTRY_SIZE;
    unsigned char type = entry[4];
    if (type == 0 || type == MBR_PROTECTIVE) {
        logmsg("the MBR has no Linux partition %d", USERDATA_PARTNO);
        return -1;
    }
    uint64_t first = read_le32(entry + 8);
    uint64_t size = read_le32(entry + 12);
    if (size == 0) {
        logmsg("partition %d is empty", USERDATA_PARTNO);
        return -1;
    }
    uint64_t old_last = first + size - 1;

    /* Growing p3 to the end of the card would run over anything stored after it. */
    for (int index = 0; index < MBR_ENTRIES; index++) {
        if (index == MBR_USERDATA_ENTRY) continue;
        const unsigned char *other = mbr + MBR_TABLE_OFFSET + index * MBR_ENTRY_SIZE;
        if (other[4] == 0 || read_le32(other + 12) == 0) continue;
        uint64_t other_start = read_le32(other + 8);
        if (other_start >= first) {
            logmsg("partition %d starts at sector %llu, at or after partition %d; "
                   "refusing to grow over it",
                   index + 1, (unsigned long long)other_start, USERDATA_PARTNO);
            return -1;
        }
    }

    uint64_t last_lba = sectors - 1;
    if (last_lba > MAX_LBA) last_lba = MAX_LBA;
    userdata_first_lba = first;
    userdata_last_lba = old_last;
    if (last_lba <= old_last) {
        logmsg("partition %d already ends at the last sector %llu",
               USERDATA_PARTNO, (unsigned long long)old_last);
        return 0;
    }

    if (options->dry_run) {
        printf("rpi5-resize: would grow partition %d from %llu to %llu sectors "
               "(%.1f MiB to %.1f MiB)\n",
               USERDATA_PARTNO, (unsigned long long)(old_last - first + 1),
               (unsigned long long)(last_lba - first + 1),
               (double)(old_last - first + 1) * SECTOR / MIB,
               (double)(last_lba - first + 1) * SECTOR / MIB);
        return 0;
    }

    write_le32(entry + 12, (uint32_t)(last_lba - first + 1));
    if (write_at(fd, mbr, SECTOR, 0) < 0) {
        logmsg("cannot write the MBR: %s", strerror(errno));
        return -1;
    }
    if (fsync(fd) < 0) {
        logmsg("cannot flush the MBR: %s", strerror(errno));
        return -1;
    }
    userdata_last_lba = last_lba;
    *changed = 1;
    logmsg("partition %d now ends at sector %llu (%.1f MiB)",
           USERDATA_PARTNO, (unsigned long long)last_lba,
           (double)(last_lba - first + 1) * SECTOR / MIB);
    return 0;
}

static int resize_kernel_partition(const struct options *options) {
    int disk = open(options->disk, O_RDWR | O_CLOEXEC);
    if (disk < 0) {
        logmsg("cannot open %s: %s", options->disk, strerror(errno));
        return -1;
    }
    struct stat disk_stat;
    if (fstat(disk, &disk_stat) == 0 && S_ISREG(disk_stat.st_mode)) {
        logmsg("%s is a regular file; skipping the kernel partition resize",
               options->disk);
        close(disk);
        return 0;
    }
    struct blkpg_partition part;
    memset(&part, 0, sizeof(part));
    part.pno = USERDATA_PARTNO;
    part.start = (long long)(userdata_first_lba * SECTOR);
    part.length = (long long)((userdata_last_lba - userdata_first_lba + 1) * SECTOR);
    struct blkpg_ioctl_arg request;
    memset(&request, 0, sizeof(request));
    request.op = BLKPG_RESIZE_PARTITION;
    request.datalen = sizeof(part);
    request.data = &part;
    if (ioctl(disk, BLKPG, &request) < 0) {
        logmsg("BLKPG_RESIZE_PARTITION failed: %s", strerror(errno));
        close(disk);
        return -1;
    }
    close(disk);
    logmsg("the kernel sees the larger partition");
    return 0;
}

int main(int argc, char **argv) {
    struct options options;
    memset(&options, 0, sizeof(options));
    options.disk = DISK_NODE;
    options.node = USERDATA_NODE;
    options.resize2fs = RESIZE2FS;

    for (int index = 1; index < argc; index++) {
        const char *arg = argv[index];
        if (strcmp(arg, "--disk") == 0 && index + 1 < argc) {
            options.disk = argv[++index];
        } else if (strcmp(arg, "--node") == 0 && index + 1 < argc) {
            options.node = argv[++index];
        } else if (strcmp(arg, "--resize2fs") == 0 && index + 1 < argc) {
            options.resize2fs = argv[++index];
        } else if (strcmp(arg, "--table-only") == 0) {
            options.table_only = 1;
        } else if (strcmp(arg, "--dry-run") == 0) {
            options.dry_run = 1;
        } else {
            logmsg("unknown argument %s", arg);
            return 2;
        }
    }

    log_selinux_mode();

    int fd = open(options.disk, O_RDWR | O_CLOEXEC);
    if (fd < 0) {
        logmsg("cannot open %s: %s", options.disk, strerror(errno));
        return 1;
    }
    /* Every offset here is LBA * 512.  A 4096-byte-sector card would get a table
     * of eight-times sectors, so refuse it before anything is written; a regular
     * file has no BLKSSZGET and is treated as 512. */
    int sector_size = 0;
    if (ioctl(fd, BLKSSZGET, &sector_size) == 0 && sector_size != SECTOR) {
        logmsg("%s uses %d-byte sectors; only 512-byte sectors are handled",
               options.disk, sector_size);
        close(fd);
        return 1;
    }
    uint64_t sectors = 0;
    if (measure_sectors(fd, &options, &sectors) < 0) {
        close(fd);
        return 1;
    }
    int changed = 0;
    int result = extend_table(&options, fd, sectors, &changed);
    int fs_known = 0;
    uint64_t fs_bytes = 0;
    uint32_t fs_block_size = 0;
    if (result == 0 && !options.table_only && !options.dry_run) {
        if (filesystem_bytes(fd, userdata_first_lba, &fs_bytes, &fs_block_size) == 0) {
            fs_known = 1;
        } else {
            logmsg("cannot read the ext4 superblock of partition %d; "
                   "resize2fs will decide", USERDATA_PARTNO);
        }
    }
    if (close(fd) < 0 && result == 0) {
        logmsg("cannot close %s: %s", options.disk, strerror(errno));
        result = -1;
    }
    if (result != 0 || options.table_only || options.dry_run) {
        return result != 0;
    }
    uint64_t partition_bytes =
        (userdata_last_lba - userdata_first_lba + 1) * (uint64_t)SECTOR;
    int fs_covers = fs_known && fs_bytes + fs_block_size > partition_bytes;
    if (fs_covers) {
        /* A table that this boot already grew still needs the kernel to see it,
         * but the filesystem is complete. */
        if (changed && resize_kernel_partition(&options) != 0) {
            return 1;
        }
        logmsg("nothing to grow; /data already fills the card");
        return 0;
    }
    if (fs_known) {
        logmsg("/data is %.1f MiB in a %.1f MiB partition; "
               "growing the filesystem",
               (double)fs_bytes / MIB, (double)partition_bytes / MIB);
    }
    /* Only this boot's table write needs the ioctl; a later boot has already
     * read the grown table from the card. */
    if (changed && resize_kernel_partition(&options) != 0) {
        return 1;
    }

    struct stat node_stat;
    if (stat(options.node, &node_stat) != 0) {
        logmsg("%s is missing; the filesystem stays as the image made it",
               options.node);
        return 0;
    }
    if (run_resize2fs(options.resize2fs, options.node) != 0) {
        return 1;
    }
    logmsg("/data fills the card");
    return 0;
}
