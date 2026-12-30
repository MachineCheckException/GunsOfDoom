# One endpoint of the offline, two-segment ENet test. Runs only inside
# ephemeral Docker networks, with no volumes or host/network privileges.
use strict;
use warnings;
use IO::Socket::INET;
use IO::Select;
use Socket qw(inet_aton pack_sockaddr_in);

my ($seat, $address) = @ARGV;
my $port = 36481;
my $udp = IO::Socket::INET->new(LocalPort => $port, Proto => 'udp') or die "$!";
my $watch = IO::Select->new(\*STDIN, $udp);
my %peer;
# Each outer endpoint can only send to the room's container on its own
# segment. The room learns the reverse path from the first UDP datagram.
if ($seat ne 'room') {
    $peer{$seat} = pack_sockaddr_in($port, inet_aton($address));
}

sub take {
    my $length = shift;
    my $bytes = '';
    while (length($bytes) < $length) {
        my $n = sysread(STDIN, $bytes, $length - length($bytes), length($bytes));
        die "$!" unless defined $n;
        exit(0) if !$n;
    }
    return $bytes;
}

$| = 1;
print pack('n', 0);   # ready
while (1) {
    for my $input ($watch->can_read(30)) {
        if (fileno($input) == fileno(STDIN)) {
            my $size = unpack('n', take(2));
            die "bad game datagram" unless $size > 1 && $size <= 4096;
            my $data = take($size);
            my $target = $peer{ord($data)} // die "missing route";
            $udp->send($data, 0, $target) == $size or die "$!";
        } else {
            my $source = $udp->recv(my $data, 4096);
            my $tag = ord($data);
            die "unexpected seat" unless $tag == 0 || $tag == 1;
            $peer{$tag} //= $source if $seat eq 'room';
            die "wrong segment" unless $peer{$tag} && $peer{$tag} eq $source;
            print pack('n', length($data)), $data;
        }
    }
}
