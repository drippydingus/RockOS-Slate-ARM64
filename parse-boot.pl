use strict; use warnings;
my $f = "sdcard/boot.img";
open my $fh, "<:raw", $f or die $!;
read $fh, my $hdr, 2048;
my @h = unpack("a8 V V V V V V V V V V a16 a512 V8 a1024", $hdr);
# Actually let's do manual
my ($magic) = unpack("A8", substr($hdr,0,8));
my $kernel_size = unpack("V", substr($hdr,8,4));
my $kernel_addr = unpack("V", substr($hdr,12,4));
my $ramdisk_size = unpack("V", substr($hdr,16,4));
my $ramdisk_addr = unpack("V", substr($hdr,20,4));
my $second_size = unpack("V", substr($hdr,24,4));
my $second_addr = unpack("V", substr($hdr,28,4));
my $tags_addr = unpack("V", substr($hdr,32,4));
my $page_size = unpack("V", substr($hdr,36,4));
my $header_version = unpack("V", substr($hdr,40,4));
my $os_version = unpack("V", substr($hdr,44,4));
my $name = substr($hdr,48,16);
my $cmdline = substr($hdr,64,512);
my @id = unpack("V8", substr($hdr,576,32));
my $extra_cmdline = substr($hdr,608,1024);
print "magic=$magic\n";
print "kernel_size=$kernel_size\nkernel_addr=0x".sprintf("%x",$kernel_addr)."\n";
print "ramdisk_size=$ramdisk_size\nramdisk_addr=0x".sprintf("%x",$ramdisk_addr)."\n";
print "second_size=$second_size\n";
print "tags_addr=0x".sprintf("%x",$tags_addr)."\n";
print "page_size=$page_size\nheader_version=$header_version\nos_version=$os_version\n";
print "name=$name\n";
print "cmdline=$cmdline\n";
# v2 dtb
if ($header_version >= 2) {
  my $dtb_size = unpack("V", substr($hdr,1588,4));  # need correct offset
  print "trying dtb at 1588: $dtb_size\n";
}
# v2 header layout: after extra_cmdline (608+1024=1632), recovery_dtbo_size (4), recovery_dtbo_offset(8), header_size (4)
my $recovery_dtbo_size = unpack("V", substr($hdr,1632,4));
my $recovery_dtbo_offset = unpack("Q", substr($hdr,1636,8));
my $header_size = unpack("V", substr($hdr,1644,4));
print "recovery_dtbo_size=$recovery_dtbo_size header_size=$header_size\n";
# dtb_size for v2: at offset 1648? Actually v2 adds dtb_size at 1648 (after header_size). Let's check.
my $dtb_size = unpack("V", substr($hdr,1648,4));
my $dtb_addr = unpack("V", substr($hdr,1652,4));
print "dtb_size=$dtb_size dtb_addr=0x".sprintf("%x",$dtb_addr)."\n";

# offsets
my $ps = $page_size;
my $kernel_off = $ps;
my $ramdisk_off = $kernel_off + int(($kernel_size + $ps - 1)/$ps)*$ps;
my $second_off = $ramdisk_off + int(($ramdisk_size + $ps - 1)/$ps)*$ps;
my $dtb_off = $second_off + int(($second_size + $ps - 1)/$ps)*$ps;
print "kernel_off=$kernel_off ramdisk_off=$ramdisk_off second_off=$second_off dtb_off=$dtb_off\n";

# extract
sub writefile { my ($off,$sz,$name)=@_; if ($sz>0) { seek $fh,$off,0; read $fh,my $b,$sz; open my $o,">:raw",$name; print $o $b; close $o; print "wrote $name ($sz bytes)\n";} }
writefile($kernel_off,$kernel_size,"kernel");
writefile($ramdisk_off,$ramdisk_size,"ramdisk.img");
writefile($second_off,$second_size,"second.img");
writefile($dtb_off,$dtb_size,"dtb.img");
close $fh;
