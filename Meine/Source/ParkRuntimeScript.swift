import Foundation

/// Bundled Hentai-Park `apiVersion: 2` JS runtime (raw-deflate compressed Base64) + offline catalog of 85 media sources.
enum ParkRuntimeBundle {
    static let defaultRepoIndexURL = "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources/index.json"
    static let defaultRepoRawBaseURL = "https://raw.githubusercontent.com/twobirdsfly/Hentai-Park/main/assets/sources"
    static let bundledAPIVersion = 2

    static let runtimeScript: String = {
        guard let compressed = Data(base64Encoded: compressedRuntimeBase64, options: .ignoreUnknownCharacters),
              let raw = try? (compressed as NSData).decompressed(using: .zlib) as Data,
              let text = String(data: raw, encoding: .utf8) else {
            return ""
        }
        return text
    }()

    private static let compressedRuntimeBase64: String = """
3X1rd1zVleB3/4orkpWqi0slyQ8eJcsaY8vgxthuy05mRhLmqupKunFV3eq6VZYVVa1l0wQM4dUJJOGRAAkBmgQcZkgHsE3Wml+Q+Z
b+2rgkebrX4i/Mfpz3vbckG6cna9KNdeu8H/vss/c++zF27y7vXu+RsNkJolNB+7yXxN12NfTa3WYnaoRlyMUCsytBO6x5i2teZyX0
glbLK9bjoAZJUbMTe4G3Ega1epgk3vfCxe9G4arvBc0aFT4R10KvEyYdbLMZtrFJ7wxkrMSQFjW/H1Y7ifcEdl4+d64ZdKIL4RPeYr
gUt6Gn5pocUVJtRy2okHjhhaDeDTphrSJG53nt8B+60EUxbnUS3zP+N3rQO9WOG1ESHlhPOkGnm5RorGEbPhbj2lrJ67br/YPcTLW9
1urE0ErJC9rLRktGMzAkWTqOz0dhki6eWboFXUYwRJ7OoyH0XAs6QclbqneTFd+sdCGOage9ImV4q0EE6wOr4dW67WCxDivRidvBcu
hzu/V42WyzHl4I6yWvAXshytD+mWuYeNWgXhdL3g6XYVRhu1gLl6Jm1Inipv/EpJeEoVeLq8nY7Mmzpw/PnDt06li5UcO9G9tVXOo2
q1jQKy7X48Wg7nvruzyv0E1wbO2o2ilM7tqF69OEHYaa5747c3r22MkT3pS3h3PqAYAK9j/TbsPMwoudsFlLPP6FjYna7W4VJlusAg
ypOZWweDvwRTnPS7qwtkWR6/V6Hhb3J0VuZyVKys2gEULvBdVlwcrGCpCNf2R6tOQVRT8nFxFGyzDkaLlZxApyCFy4vwv/UxOm9g9z
i6LqUjsMfxAWecAnTp45d/Tk2RNHKl5BfRdKlHf85MPHTpw7PfP3Z4+dnsECdoIo9dDxk4cfpWzxJdIPHz959sjR44dOz0CW/iFzT5
44euz0Y2brbpIoeWLmzPdOnn4Ux8dfIv2RM2dOQSL+ESlnT8yePXXq5Okz1JzxS+SfOnR6FgdDf81xPCx7f5hS+z7BhQKsKDnVXaxH
1cMrQecRwBNFRBZyx9thp9tuemOPzwWjPxgffXChOF0Rn+XRhXtlqj89X8bvhfU9pf63x8qIg0Q73/mO2OUR/F1OWvWoUyyUC345iR
thsR4shnVv6qA3wl8AUvRRBgzS7iTfizorxcJowdcZCL0q2Wx/DMb2eG++7MPfegznDjvs0ZdvjWlSApFag1bQTkJcgJlmrRUDni0i
3gvlKiCAdtZaYbzkUbo3MgUAjuevuVzAkY1wMnyNzc1fHB8fnb+4Z3z+4v1L8/Nj09/6Lwuid27Ul6va7Nbrk/oAeqtRvVYN2jUAZi
pprcG9sGRm4aDbWYnbUWcNSquK07Ii7GdY3ON7FU7gip32mjrI3EgopgttNMNV7+zp48XCSqfTSipjYwVvt+7Et86qqFUGLNSm4w4T
V4ktOLyrMQzGTuysUElaubGClZmEQbu6YiWtBAkm7NK3y0gKTnVh+IWNZ62snGkrbuMsT3Qbi4DA9LgwGTret2+vNUVKx7FCBoCYSD
jgTYzv2Yfl6edB7779+/fuz+5WJK3j4CpeaqwlaqKktq4v8BvcFx1Yi+I5jXNTjffz4fdsu85QBjde3AiiZmLCMEMpzArbIridJRgW
gFmGH42inwnGEoStClkzTwMZAPFyaIKY3Ya57Fy03GrHnbga1xlaGCAJZES+CXeyigF1ImknMCSLSgiiRTnUbgdr5Sihv0W5jjsGLj
miDNASR7dej1dDPOaibUaFYncOquXLOKV5iGpSVcFlHFE1rDMoYRo/1GyWgnoS5lQvS+hUpZ31AliasmF70hl70l1aii4iPVBGhJJT
lnp12taIntvw84bMHYmLxB2hQIXjJW+UmynXw+ZyZ8VYMdEq3y6cC0d7HI89X0rlqFmtd2tAfhYUEuZ71GpAbuu0hPiKeWbv7GBX2y
FQ3wSucAoE8VkCUv4CXGtEQNoX9XqQrDWrDo2ecxwtpIElp8tAn5cEE1CuQs50WUAoAtLcgnVWxX75QNa141U63IrkKyrCrMyUR8kr
bH38p1s/+3jw0s9uvfZywTkRMQxnvVwu4yiIS6iofWyHS+Z85fAqcpjnw7W+Oay4/P0EFg7hvNskQjus+caRisvIikB/fzd78kSZ7/
BoaU3UM8AiLgvmRY6trJiZwuG4CVR0Z/QMEAUFIK+ASwMwowGOYTOFvm6nFtbDTuhx+wp4xF/Igs1KunV1GAh/ijToOUCexGNWrejT
ppyWm+tPZoKVt82OCEITpjG4/vng81e3/vTLjRd/M3j3k61Pf2OAt7nVYjgABPxVZv4OLsQ94+Pp5INT3t7xcf+ujEMCNjddsXtivl
IlMpOJ61y0lkMsKTVE206gXzRquUu5zdCJxoaBb77x6caPP9p49fcbL3y88bO3N169UsCW5BLKS72fpjjljhq384jFl+/4XJEogRn8
xGvGcL10OkF1JazJNRQTt1pPDwhKYX8neFxhu20ODX7CGYQ1b1aRCFbjkYOE/EmrMOBOQTDjL7wlCjHxZwXMgjTiA/UmZc1VlipRec
2RwtA0utwxsAuiQ47OaJIufWxVMwZjY97JZn3NY6642w5rJVja5mgSAkIGFNoOmgldp0sBSlQCFJ8I7B81kWoGrNmJqigwSMrWtocd
oFLOH4mC5SZsWVRNzKVmZIiEgTHKmi6r13iECR1e4hrTSWKB1TW53jf5hSRYQi5ZJhosTY0uS94kydNA35wsL8QDU96e/UQKK14QGM
Dd3x6LmC7k0nBHYz+iQdGE7nCuwNBXALBdhF0DMq6woG/XWlktrGxIrzS2pn6ZTZ45Pnvu8MzpM8eOHjt86MwMto1Jjxw6cWT2kUOP
phPOnZk5/dixE4eIdfYKR07M4h84TydmDp85dvKE8evcmWOPzZw8e0aw055XOD1zeObYd2d0hleYnTlxxPx9emb21MkTszPnZs+cnj
n0GCYp3t4rHAXm/3uHjh8/J+UJ1gLAdY+3kJg9/6Kp86d1oLGICbH/9sol+H+SHIjvv53/t1BN2MRjfTRuN4pL8I9Dwgg5DtzrCWeL
pS8vRXUUnhXP+0gkY9bc+QX7okf4NDOQtFL1G0FLVuYRnD197HDcaMVNuMoxY7dXmGIiNZUrsIdoGxgf2ej3gZotFr5TyBAqrALt+v
fdsL1WJLIK7pygYbFjIzJJzByKmSf2H7Au4gK9XKKCgQeoUF4LxAFNYSrAWC28eHKpWPiWLUZYDBJEC1TyABC901gaKFeso0hnzLVq
LbWD5UZIHIlRs1CwKhq1xPCos91eEf8aRPU04Cyo/R2sTj92i7nvVh2ZcL7x7KWNN58dvPTh1tVrt975w61f/Grw4+e3/vDUxhcvD3
74yeYrH2y+8fHm608N3nprcOXdjZ9+9PX1N27eeHPwk8tbf7w6+PKpry5dHlx5GipuffHbm9du3Lz2wuYrn2BdKvzVpSeVdBFXYkrs
F1MMgrXG8acY7P88FttmstVo8zhsHq/DInbzmeyuYl27FqfdNZnsXabkf+SO5INdi+22Guwa/NvdFhg6Xe1EajhkpJI/GhE7jrKiHA
ECQYPF8fMPm+U3txQpAbGVXBTgJz4OZEb7MOxo0dhSi1YmNGgMmq72Gm9hmrtmxrzmO631c0CPNofxSqGQYqK7in2wqGmzHUG29flK
TaJOqNha43hB84LBe+jQ7AyOXfxcgYVrEdW2bvBQchtULZFgMaw72BYhHEgdLuD7gG7B/Zhb0JPGl6IiF2gHqx7QUnPOKBU3LQi/6X
LcjpYjxcaWg2o17jaB0eYXrrMGA66ygIqMmpCz4FtwYiMBA+sbiACG5es9HwI8uEArJPIQU9X4eQUAQSa2uslKccWqa+10X2XoL703
ohWXxdSXV3kImp00wQZYN7iZEw06MqEkZR8m1+8IPuiKMuFOVkb5B3OzogmztTuQfQgSL1f4YQnVjPn1JzOEQNsIgCScLgXA0xoHQQ
AeTmud2zVbDpoPMR1+FPiXxaB6vigm7C5eA9jD2MBHolhZpEPrhYdnzhQQQZ1ttVwY234DuDXIcCVDdFygjiwiEpSYV54ouxqsGA62
WJTjxjsOB4gVzbRHZg4dKeArkuqAxUO2+MhA+laLp07OnimYlbFf4hwxG5jH0OCEUx2Y3JaZafJc4w/eP7F/jwsxavXp6RObQp7Tam
gpRob0dFiL2vTqj7c8CU7NQrBYTcg9VKu1UaFgyqWlaRnVC5tnjfIh2OH79qXqqLIj4pAQUhkR24arwYI9ubFQ3dzAvgOh8mieCS92
iqlDbtNeap251DSvtPlWp240fXVhRb17ojNoiOst0iR1PYUpaJ8UgYzvQPf5rgiPpcKdeLGYU+2B+/c+sM/3U+1k354wZnl3Oou0BH
u8Cgf4ISBbzoe17dZJvFPodWJhms8PXuN7swXtvFBiHk6PCtz1Q0G7G9pHUohdt9lQB9DHqkujIeLT0VrYCaJ6IuUNJLQzwW1sLe4C
M3Ih9BbDEFgNHlhvdWWNUyM7nRoFkm8+2U2SqOm5+aSycO/EOKSNz9334EJvz7g/v2h2B+DRqgewUWMH5h4/uLD74NgyYHav4PvZoF
tdgQWCkxyeAkJguz1RKyuEzNPluQLMvRF1omXUvyks8DlXjRYyl5oup7EOrO382EqnUZfjz2xeCLHx2EDziMILOY8s32QHYUFXgfuM
V4HGnj5XXTpXXamfi1ud+eTeqd78YlTDD/hv7p4Ccg9qgqPIbPdgDXQKajXBMfaxaO9AJ+rUQ9yJew9Cdaj6d118XPMaMXKMuLfl9b
393r9deg/Yj+TeA/NjVONg71AH541bhKJ0gOTaCBaY78E/h+txt7ZUD9rh/KJvA5t5CYxVVTkXIr2x9Mi2rv5x84MXBpde62399kfy
i9I2P3pWpOHXV5d/9tXl33/15LNfXX7pq8vPDb784VeX36Hvt7+6/OpXl5/q/ccv3/6PH7357+8/7/2fz37/7z9699/f+91/PPXZf7
z+Su9sU8w87s0ALm56j9Gv3p9/+edP//zZn294f77+5y/hvz/8+cb/frL3r0/95aO/fPaXf/b+9cpf3ofPq3/5Zx+OQBlWa+Tr65cX
9HJZ88sB9WQl7tZraVIiF+SFTJKfC9TLaQojSVgCrh/w0ti+PQ8iyQInWbY4Wg/WwrY+aglcJkCLd0KvHjVQmauzEiBMwEVW120J2a
OXwKWHw28Ea161HgbtsneyXYuaASDw/RcvKkhnCS9fU6NJVAt1U0uAlLpQbtKLWyECJ3Qmm4ehojwe0EYQtVFBr0GaejHSB0GtlgB/
CoBYXSvbJ0auCiNjYn2MFFgCSCkaSfvHSS67HboZunWnQ7i0jklisEjYMQdTjQwjGpGXCvllIO8OoWyhBgajN140lBZVLmoz6o5YdY
WANbtX2CZUgmTZsyG8D+pI36yxily0FME+y+0se2KK2BLN0YsS3Vw3CZe6deL/Am4wQmmYIKfoSuaGgInpdryo48DCkROzJWNwx2dL
HqqAxt1OiQBYbN4okC1h0FCjIvBZxf3yGkDlRy0AJAeGFPnLgmNeMOMJYdqSJBsEJVfAK8aQhFsgw0/LBmWW/8Yca308ocq3LqjuCp
PhSjO0AlwJMD0etSIHFZdZ9KYlqDE/TcdlSwJqPK5yum5Av90644C+JJOkChFvVDJqUYJvPyvzigdChyLzbTnv/Rnbi8t4n2WlKyo1
I10Q2Rm5mvSXLymYrqaWznaEBzt7XLz5xfNbf3pjcOVf4Lba+OTJwUtP4mOnfOnMYPZ5/6Nmq4uMnrFqrr7GUlRHIQ+XBPRFHyjjT2
l2XAjqUe1MfD5sSsU4lJhZ+nguNzX2+Nyh0f/Owsdz5dGF9YnSxPi4kjxm6szQgIQun+iviGllrRjk5uA/Onfs8agBqHd+rNhqLve+
3wqXe6vhYqu3HC0pSSJVa8BRRxbDESaKGVGRRb3vpp6hkac1Vfbc/+B9e8b3iTGgAFbNfffYwvq+vn9vKnFPf2qqZyft7U/509Y4uS
OenJXwnwdIizGAfUDPIPTQTUqJpBLB+uPlbjeqmbIsIQvvLD2AukBAoSKsdJthUg1aYTHjZQfLmLJPlCYKQteUbxqivjnW3yMgWkCh
n8Aw0FobddQlJIf1msQk9pIRuBmwpEBoqI4pa3aqXd83/uB9/l1efY9nvhs6Hh3FpVbLv9srzLfnm1Lv5UgEF1RCGuwVenAbRf36SQ
9nMnUP1iS5M9S6B6vhf5iI2yI1a0WLhay9v2ujUOeXhjLpyQNr5MokNVhTtwduK1lOHlo5CDkn4u+t0yEKpMc+OurMGAHBFPgcVPKe
O9zYrT89M3j3fXNLDbg9H64Z0Ervq+rGAwjFwUCiLSQWTKfJKfr60hWV56DaQobi1JytJ7WAR0rdB2PGhslFmjJXbNJR2ZLyJm+xEw
fMjWQoWaXum74XotDrrqqG0QFeCZJHaJ5FUzPMXip/+GK4amOTSMS3k7AzdfbM0dEHCtspkZlTS1MXmVMzHpO5zl95WhdHV1dXiZUf
BQqOe69lTQyLuA8DQBtvXnvr5meXbj3zzOYrHwxefGvzlbcY0m9e//ngh1e+vv7G4KWrgyvvDj5+ffP1pzZ+9N7GlQ83X/lEoDn4/z
d+eevSpcGV32/84aWt968MXvuAH3hF67fevLT13mWVd+vD57euXsYH4s8/vfXlU5vvfLz18bsbV346eO6DjUuX+a0Zu/ni5ZvXXoCO
N37+5eD6S4Nf/37j5y96SHFVNLml+5G0mvxIkWkoeSH57eRQkXsshO05MnbcvdsQdxcV4ameqh2Sk7Undq5XqDU9h1wyplphpiQ9Hi
pDj7Ol53HZRqP3Pfjg+P5xc+iw2YfxNc2jk+UtrgGZQ/wF8FzA/3fCdgQX8g+YgU9C2IFaCe3IqgjaAmzpXirblAK1M+WNZ2Lc6oqn
xmyTACK/hZZQK8TQnkK16EOd4rh9H1P7cBVC0QPexJ4HvGlvwqvwTyD68Pce+Zukx5CwFxL2TToEB7d0+zfMzui1vs0qpXkT2iT3TW
JKvkncAZCpQ7t54582r71587MXNl65uvH85c33LgOquPXMC4ASBi//UxryYvX0oD9RolLM46li95mFzk/qDYtYVF8+R/nWMdfdaJoy
LgtryylDldk8zPqNz8XrcdnImzIeAydttWLzp5RjoPCz0erQW7YlJcnSKWGRiVA4lnrQJYHqUuuCSjxCwc+T2YYitPte3aaT4yg4S6
mC1bPvAnPGgwdsgL/z99jN3762+eTnGz/68ea1X9z84unBjZ8Mnn2BIQkQPL/Wfn39eQT+Nz7deOFXnAVXwc1rv958+enByy8ChG1d
fbVQ0prJ+8b3ljxD1FLx1lmsUsnQ+uv3U5PKkKvFBGq50lWes60DkNYK2GalrT1VgN9PKZdkAZApn3O0AWRxoSfsDol20SwynSXWM6
wc003sdEgaqVgduoX6u/J+GUoNcnaG0q6Soznq0xlIMqe2uRZqKinVakWh5UlszRNg1XJBYifL9g1BZidgkAcCU/kgkDE5d+ntDvNv
KhTyaiGh+UtoSvx/im2Q6iUyd+Onz2y882u4N7f+8cbNL97dvPbaxks/vnntX2B0N2+8ufnPXwyu/GzrnQ+23v/1xi9fBmp28NKHqH
YJNDjM5vWnWP9SUgdXb177zcblXw3efUHTvcLYTeoWZKrdSI2b2FL9wEWX9UgLAc3Gm7ANDbrl5KvdbVINhvG12hOxFK8/ufHmh4OP
n9+48jKuMRkgiQEICyTD/EQ8TvVTlIUk+sQ7DNF2zpsMwk3OLHU9pM6Lc0JOziS7oSQ+nBvwNTkstVDtl8vh1b8pMW72rxRExCj+tj
YL8+Lz4uhruyW0ZxIgp2yc9o6PTxq1vs9PK0XfVtxMkzcZ9kZlR26hr4TbkapK86PBT14YfPEKkr4/v0odfX39Cqn/CyzR//r6s19f
f30dO+3jWmWsjFRMr+TksoGV0voSM9AqKxN7gM/qe/0sVJt6ZEqy3yDDZtJthycFTUOWNCntCNwsJNMpF7eIPvSx0GM2FFcNGlg2Y7
2u7tvWRk06jcDVfvqHg48/h9UefPTzwZsfoFzgj/9j61e/HVx5+9Zr71rLCy0bKzK8C9ywEnt6UPuWu1eZuyFUN/SeoPHd8H01dkxs
hjQaksulLS53Wbpf8ie/Bi6HHbZusF8BXUW1YvoRjk091z2qbb0NouqxOq12dy202b6b/TGmy+8QXweyO5QPrQkJ1QT8Mr2UMwiyJ5
BPnT7/JWwJf8sEzbO21oN5cGijcwZJBo9/E4Nk08vUMGXX/DvDGlILHZXIkR9FTN1WtK9ro25zjipzhv2QlG6zur0w/jmfIeKmti37
v9NhEtcvhCgNInKlkEhdVNLfWGrHDQ8VTOLVptcipwKBcMWwHNI7PT3wBJ2QmwPmrkY/E+lvCV0LobgJ9ULKnhaKNLqsGbMGHZFXp2
q33UbtAu6+nNYMPkIa0mLA6MEHSKVly9CIk4wnJk4okxeioH6SJ+a+ONllg2o1bPHjd0EOoGCSFnbxWpRUYxhOuoJTEMpES2tOseGW
oTu0Lud7CIUfYp6T9rXDC2q7erk92xqpNHcbtjW5FjXa7sYxhcnyndI1nKZ0pacLb0Sr0HcFKST/zmnTjwU/Qw1Wa+E7+tTbqqJaS2
oBVNFRHBKZvizlSdXfYhY42gr3qu438jYghm+BgzMDYcfrQoWg7eUp1kO3dQlEB7oc0vJGramp1BKREy3jhOniPprF6coVtV3OkAWC
EHxVyr+EnJGQMiLeCct4cRfajDJqPBY2jnLHZ/aYrQF0qKM4OrbYQIClmwMKJZkq2lgi7UQJUy0zrjE240qnjxXu6F0iEyZMVwwpVz
U8Fct+juT7WHglbpHknz4OePvpY/duV7Jj67vjpMm+aUfebL6pgYlBAZBCmRLpSDMlwEy2VIc3LcsHhyO8r7D0WEmBhOC37+BCZYjk
mNgYTfvu2nzzWRPKmNs7PoG08B78Zy/+cz/+88CCxTTwqCTn4Or5p7zMaKl7WqVaZbJDDCf3uCOjF6M0K41sy/Tz9mxjdePfDi+5/W
Jq8WfqeNSVVxZhEOUeqp16AMm/vg1sQ/QEumUshrY0UamGGhLEgrTIH65MatYw3PgJ5wtx2+YX9+68MSl60y1laGFy0ZS4LrMXkZTq
SPoWMI0h5nbo1WBH/gxkBwY45k5o+HWxBKdiRV0WqNVqCvHEBItczRWvKF3AriGZdmjNooHWXGxgG39yO77Sq0r02/HE9p5rlPzlub
e3btxwPdZYT8BMJqJlKGBXbG827MjeFzLfhA0Sw6ZF3PeiEV0UaQiLyJBri3obUdMW7efZjQLRuqhviPTlrnooIRUKvLSj0Ss0mCso
Ehof72cYmI5QF0KSM2LR/0XOYiODzGF7nkXAJBkEjDFGp3eXLss0YA2znqqyMcWhE4dnjh+no6reJOwnpSxL2BTV3fdtAssRwgjCzu
b25XUtt8WitsjDS1oCkFIl2dE9kvLlFiyFj6gnEwnMcwWmWxFV8NdoPWgud4EPxqQq+iIaxQ1tx3VMaKFLhwC/Lo4q69pRVMUoLKS6
tF1wubbUSligKReZ1ndbYh79EVct3BYThBdQ2Zxt5g+a80UWq5gWPPipATfjh1jRaq6AsEyebpQsHH8pBTX8gUpP+Jd8hi2I7lFPD3
oXEyLlOsceNU3eterBGjksnnImOvwtQbwBYCkeuKOSnKOiI5Z6iBWoKqO15nMNRVEXQpTOfG2QmYQNpawDkZgyOsxYEIKrk/pQmLQt
Tyrtos2ulerP7US4KXC4L1uTWJvhCBuOyZRXMocyH85U2UM0fI15LhKTHUojELMov7xSdg4lIWvnEy1IYJBprywpjUjtl2Y5hu1JQH
70tJzAwR1jvXBmDKqfSagKp3XqVODDgRzLtDdikpIiGV3ljszRo+p+5Bj289e+YcxC1nO2aEzqGzh7rjG8Bgxmfiq0zf2sySAcNUmT
3ZLXMPyIDAk7NoXFfOsQGLmty81dX+z6P2kJ3CqV3MOCg8o5LLofLNR3pNT9DFdah8nGwBuT7ue9/2cus9CLfPF8hEqJ2gW+5TZLKm
nMYakF7Si/THtetJQktKBb0Jw8T+nraOzee71GbT9SrWRIgY8gkx7f7QkKxImIQEO1oAmdtAPSK+fUBL07ddD9oF9GB/bYHrT1SHix
4rGtBd5tNJ0Cd0uXIpWgVy+y2ej7wjvMSrBn/33bVFaF0vVXGkF11mjjPLrtz23IKk2NqfKqRVybQzOzozOHH4Jrg+p6wlgHddlJpR
SXhRaOqp969PDs/XDztYJaDRaoJDYs0WurFioIk5nq4hFutsJ+su7bV8J2MgdslacBGzXUkKHUw9XGTFO2ClgxanbonNAAowsAKuQu
o1DI60Y3QN3kNWF3qSdSjVorYfv2+zSnltuG7BRNgSqCb3SbwzxsRZatRcuAGR5CndgKvikvo5fzlUaJFW4zmzCq0HjcShWPWUx8GS
qKZmR3beA74obsTjoZyujEKEidCK6U28l0C3NYRMawhb8OI7Ec4i6gio3RKVfEXiG7oN5G0/511TTgQMqGShInZreYmC2K9G2aJgPs
YaOkAjsaZz/TLeJjx/8m3SIKRqfT0M7mYNQzGPSi2uHHRgb6Ftx+YfsCol7yYkGvjA+dlgYzkaHQLhwlkHctrwFkV7dVlm7sguV20F
oBbsZywMo3OiUJ2NGOrgRNHcck+kOqrVqPmyFGmykS/W2JxsWLWXM1aKJqITpkgZpl8ug3C4Q2Rhk5hFvLEVJKSWetHpaawYUSckOl
xW6nEzdL0VIbrewCtLZHYb9sD2jQRnzBYE6ROhJGoAZ5JCh0XCYk/8ceL57qHTn23d4sC8N6h06fOXb4+EyPJG5/f/bkmZneI3MTo/
ct9I4f6506PeN/e0xNSvlzDOrni01XvN8s44qQZRhST3uRrOLx7IbFKuPWCQuZSbGyLiHFLZyQjtoKD50uWI0U0GYso64xR7SKormy
9aZu0ZGCUSHfaTrbciGq0941y/SJey2dgPNCUPJtNC/HTZURItw3M7ZvVD5W5tvkXgXVWsgD4Nh8c/eYT048W4geWrro3HzHm++Ojw
fjC7ulTxbhaNGXXkMfimNAH03bixg/lXYsOtZ4pTpy8rFTWEI4MFbMa2HHr5C6hS4AOJDCyHKkniOxGVWy6PML7lG4RoS0RvwhOoQf
nKFp/EUuXgr2nEhjZbuzrQ+KSBBd0OE2QFZqFuldSdwVtjoPOp02NWLrb+iZIpMxzTgELp1DUDyCAx9qE1jyIareOcXFLs137Z2SJg
oNUmBeDxqtCjoRLXl1uKMKB+BjGT8Owsc/dGP8vAc+g1YMd/A9hXtgiIsJVvEK/ezVMBZcr8B3itBRr97pLXd62GwPG+xhU71vzdd2
9741d/G/LsyNjz4YjC4dGj26sNufxBUrnit56HSms+bItTmgCmbMjbPTWnTRqql6mN0c5y+4AggRSknUnljIMt28WDA4r2mG+GPNju
hSBYopeRP3IQus4qMYuRN+WtmHuhZBEuj7wJQ3fnFifAn+R1KBIpfA1NoD4065GpTyrXHxihPtdFgaQxXZRTjs0HwXKtQKbuQF6UIS
6rYc2BDDxPNRVuAzbFtdl047BHkmyTSVcbYT1RPvb5TG6NLgJJHRiY/J8CElZRKQOl0yTsSxpu2Y1hHnyXcUSiZ7QuEOWLi9VatZEl
gdAG7cxYMMfOUoOYo6CCHetYArvIr2wWJ3Os096XwbEcZH63Gw8xly6bs5x7/u/JATpSsj8e65/1FAZ/dMlPc8Rn8f2F9+YOvl393j
EW3lkRvRRHGZHPcD0zIRaoPppbn5WrkE2AsdWM09ev6xxvdWocmbnz0zeOqpm1/8aWHaHyuHF8Nq1qkSd6+lwNMYEj+n24zIZSUw3B
VvItxb8hr4976St4p/gZ+FfsUXDEKmffEn/Hqg5MGQ6EtrHGfubQNx5J3t0mOogtJGQrvY9O4FJgVHPNeY2+MgXXKjBgjTjv3CG4bk
bdA5Ajybq1xEEj7tBst+7qPVyxgUdNQkdOo715apmWY20kQL0nBiwod6907hO+e4vVw1IaelITYdR5wtdqh5ka4v0dNFpFVqs6iZU9
wDizmeIm2e+PZ6DW/6o7AY/w3Yt6LfH/32OlQqUvJjQGasFNFlwoSdQUPw/f4TNqavh2Gr2EjSdAUSYhzRsVgUj4I0UOBDz/CzpEwG
2Ep8P3WSZtkAGE8TMp4JsJXsOwxnH1a75DqKdZA43EMHdi2AdXkCBSFtWPMnoGGgLqCEOmnoiOw4+iGDTZXF7F2vB2RXOW5yM9UVcg
otJ1QWAy+6a2swJkAfZ6j9dptsghIBG7ISNnMe1rXr2HqAD1c0pN2eHK83SvAAHMVqMfUEzXUOIgyyQJaumDLvE2VaVcRss9oz5fhy
AWACQnopxtzP0Druak3F1Kae7jYT8Wr6xFLzCY/0UWE3GswpM+cMiBYWgF9xqmsWmx23a3DolHSOGgIGhLa0SO2U2M8cXC9Nh95WJ3
Y2WMLbM1wGIKDC7Jocv/BAmrzE6aC5HDIzUTjWJAVic2xcyY2dxFFs5IssqzfQ2NxIV8Y7goI3R0UDn1WRBTHAY3UF/SIVqeIBz2o4
A4giGsbFzu7djjEhDnEuWlBPFUtNHiSklbxoiJ0eF5dnAWVChphNCsgqjKAbUbMo9sMeaL8kpuanPenS0CzQqbe7jwGbKTbrTnZ1fN
tdxVdx+LcVVIHQdrcUYExsJ44jFQpJrRUqcZJsOOVdCFqgJ2vM1dEhJGUxmdo3KUHBerJVsxSm8ytpZlbCVYRTJD/jtccIQ2mZBpBI
0axrzeXOuxVgS6WiHyCvInbJaBI/6f3fLyPMwh+3HWOYsJr8gECoyFzfkvOO7BQzxl/KwFQuB3GaggS317y/Ld6BpayJiCCUFkPPol
KO4Z5caGtbvsnxfSTLH59UBze97iGyaoVNfDHJvwrF0JpBK1kh4STfE4bJnePJB4fg2+YihoicYSnNKLimJaTdjzIiBIGTq00YXSts
A79MImuONE0QME1zZg0Ol4o3gCv/BJgRRYayIsopk+pQAzE5CdIDmXLPoqCV+WaQi2nezXofxBeTE7zYyjjcDrpdpgnxayy7+PDz7n
K1DnhlH6VA3GwD061WQ/S6wvYyGLi63YQ1XGOQI1ctTU9ESYADH8M0IaeGwgvoUbrcXAy9Ogaykte4uvSwpwyy6bYWwpnSbS6Mq7wi
wEw0nrb2qtfl+1aGU0sE7VwDKwAxXLAjwiEJRiC3D2dM/hql3bshCU5QCgzFy6IJJQWGGnNJWYBUUha+TqyzBUUyAs0FzfM8FGsYUv
sTuxJFZFck9F2MKTLyQa8oN6xcLlOiPkZVdgVHqWXxk3Q/jEZJvQgYd3wVCTskbcRXkoJCzvh+LtvAb+KkkHpQQcCEIpEsJFXvZEdL
ALRq6HBea0VMoZhV8JceqvDYcmVMQqcxuo25BbGLfkZMqSbykHW40A7HjUbcPErC7USF/A2r9aBthYW4DQzihI2TXgqZl0y7JpTx/C
AzQ7fWv20LrluXXsfYTR+9cevSs1nuhvq7UhF0jwBr10yEitdcAU3v6KWwHp3nj1qXV4OeJKuARUjpLriAD7dQYsG8RlTITbkAeAUl
cTvlKsd0BckP0ejwMcsTpLsSUsO3FSxGdQ7dbWwZBd3TPy0sTpuRmrXWTaLrhpRqdeOGpZ1OdLbOoJjsTdRVuF3206qb5N/DAYHKOB
qFptol57NtJrnLpLBOc4UGqfLCCUUljAIxYabSIhX178QAaDsQc105tAPhxkEtRlkkCc3DXVqCbQ17QWVUcteVm2ITL6f5SurxNeEQ
iEZJTskaR5BUCfZD+LujgSQUD3o61Xp6GMS8ED9zxIDbnAWykE1mCY5HkpdL+p+m64rtVhL9NuCXHcTZ5EUol7VsFcCJD4Rk3EF2s6
uTYDd9uxWp+My9MnuBZc2+/Yx1m4U1zV02tZ15q6YKZC2aBQw7WzPedPQuBR+5K0aZvGB0DkkxmT/I7ReAGLlv0UkEdjkrRn3qBTN6
tqWd2WCmPDA7C/lNEQG5bxyOCNS1WzPuB+smYJBBOw8LD6TJS5I5ScfXc1RtwfUISyVcWNDJ0l+jTkElqrTNhAF7LLeAbiX1oa9G6x
1OYHej5SbVJFVfVwhNpQiGuDy+9hmtVXbYmilK0U0W1Uj54tYTxm5c6x4+e84VoSGG+7ojx9UmqGw9/4+DNz4d5rVaA4rYWtTMwFFn
w5U4N8L5Of2ynM5TdirCqU6WIQd1SqHg8o8jdMzU0lBRnwPqtTu2E6U7WpSNF388+OKlnS1KWU7YmqqnySzT4M30KWk00Yia6SUx84
OLw/Oh/kGnwjdEIdlwYY7fJHt0174SUDLxKRl0XSLDOEiHi7dZg1a9uxw1ZwWXVpTsms3mKSI3zUCqCtynsongcOtw3s8mYfvQsgjG
mlVAeGsUpid5pVhh8VhDx3HOnhi9yuDTfqLmqF9l0C9GI2hGSyGbzAHjHycJJS+2oxq64EhYDsRsv1olWenkUpoHbkWkSVUEgnYbOR
KUyHurxcrZEqagFX0XRQHIoiKfqH8T6Xzq2LnvzpyePXbyhOQzAVIPtVpWHStJcazhGuciNyLSUHGEE8lbvUi9YLZ1QXdeGC/D/ykG
t0Ouz7EMflGBatyIqqpANQB0HbdFt/IXFYxhD9oF7TQIewlnyVnFYatWZhY1ATAWtoO67i2ux23RFX5SoW/df3jfkaNHVaGoKueFX/
z8WVJRQljXUE3dSLBLyridXEz+clrjgJQuQU3typii057xk+QX/GTqE1EtW5J2ctyb/GX3Vo+a508FHZR9JaKckWIKDGANaiJdLIT8
abcY1WYuBo1WPZSlxE+nFMayeEQGaaGCRooImWKWPcFWeUZZkYJqR3Cyim66fCS3WlE643YVkSxExArIZZeqsBXtUpVrhLUoMErRb6
dMFdCKUQR/OiXQ+dTsCmCt70a1MBaL4iQqIlwJpbqLBuyp5s1kWJ/1lajZqbgZZUwVu4JxxsPaGbKyTyqCsEpVYCt8HoV2piMqH0ap
aQy7mapm5+s5wKFvoKZDFGZUMjLTNdYeyZyQlS1mptIkVObXsgC1L8BH7U+3hZa9s0bNxFjxjFxc+JoSplRySpV1kVSX8s6EQ63oh3
K5rLfZlplKZVSRLMQd1t1KkqrUXSpTzbvTFImIBsv03GeQc4R5jN5kuY5UVy4kpJFNBLnMlDb2Lg1loztZWrp5sYymp9lcl4uIdw1Y
JKcOLqdIMh7R1uk6S60K30mk9ooqnhjZG35uPfPh4OPXb37+rIdlR7lwP7Ox1IqKFqWvlaxWhXvTdz/9+voVJAG8wdXPtz555+vrzx
aQYKq20RwCAT+7S2u7hnU4uHp98MPfbLz5u83fvuZxLeiRIpXwY433b5feG9KrugHEa4ggMPiHIRxyXEWra16UJLgo2WUwBqBTCJPs
y0JcnpHTs4nArJIcHMc4nbKCjpoDx8WuI6Ng2z3I1KxeKO9I/m1ttXHEvrqz8nLvcUmmiAje9ghVctYQ28KVrbDisWs6mfZdL6dYDe
r49gp35KPAXAyfpl02PVU7f5vpytFVvJGRrFHbpYHuhmZrhyR82nXs3FKmGwWbWKBHFgOAzEcXRXzqFx9BchpPQO5F3Qg7Ab6h6dJm
Sqq4Rb1yHeNStnKd29iKkWyMnaT/4ofiC7WzXb5OqD3bVZ4zW7ko7jObX7KjITK7WGAHhhTCsB4I+3hAYPjsukb+DQ/DGQ6TUCgAkH
lBxVsnWAG8sM6/jfr9voyQEU08YJI8+NOhqNhz+PFgjdyGYCEzxaXh6X3xaIgQxzS8SrBLBs24udaIu8kRt0pWjl2XV1g8q5n0mpnu
gBnnWQ9yqZpWrrMKXOIRhTz1b3tsSnhLiEKj8hZAWxSuCpMNQZZaaSno1eDOIGoBr53l0pKpFo5QYObMFjhr2xYeC5abSNVmNSHyct
tA2hBmaFeWibm1hB6JWJ7jwFA5x9fNzm2JNyvVgk7OrVmPoAdiOox6MjGNM7JKzVyQm5s9SQMJ7Rg96fqkARqIN3WjtpGeW1e9sVo1
Veq29Y7GdWY8M2qLvG3bYGZph0N3Vnh4XwpXWz1lnLJ2iOFZa87iU9o2EDXbXUZzY2ZiUoBl5OYvAyGbk610G1ZOPvio+yRNUsg8X6
6ETDAekowZWTzwyEiaA3auOZP5U7LQ4Rtm1UGm3J2YQU0G9cVu47YHwkKD3EbNsmeJi0xUF1m8p91TFt9ZXQmr54d0mD7XyfADXUtj
6tpwDN0JAFE0DyWJc46M9O1wbB5yHYob2QzerkZJ+ffAStACoLavAU7Lnx0aOmbUM9K3m92xBonv0tOjjNzaF4QEyah3QcuPMmvEUT
U8Qq43SYJq1rSyhreATqLZbN5tQObk1l8NF0nGZVWVibm14mYd6MeHSRpt1NPJuTWXIVMOyl4qK2e7HXrYKJy1UWZ+PqSsdBuLTTgp
9kB0cj42F673BSaQ2or26ZdskOFrMuPIZzmq2br61NbHX2Aslhu/23jhVxtXXsawLm/+7qtLl2/95MuNF39z87MXB298ufnsM6js8g
JGmcEYNJ+9sPHccxzKhR0jcACYzVefv/WLX208+/7WO89zHBdpaCrpKUF2dtt1qXPGDlvXned7Vhobm5u/OD4+On9xz/j8xfuX5ucX
RHhh01LJCNdgWobdjhtu33HRq55e5sj3doWcu7ATbkNopt100zU2Yvjm5p/KObelzKAdaeumCmUOCjcyVpyuPN6bL/vwl3gkLNujLx
UDWjeAHDg76LbsxXKcblMB6XbbMPbO9FTNoY+zTMJ0mAiKF4hukUj3U+v6kOJbh3y2aUsRQ9ehgXoO5LimgaNEZw5jtLzTlfmx+bG5
x+eTAwfvme/uHR8ni/zITwVJ72qVkylv34MP+MALhsH5lB+3YBWNEubGDbu9uXJpcmQaABkg9Ovrb3x9/fLX198CeP/6+rNfXfqnry
79aGH3t8dKpvGbct5LV46CZnRFDGzyqqtLgMWy1CkoZCXseS28CPQNLRBpwZZbqEi8TtI0IZ8krphWiBebCpdEZd80Y3LrY+eiPgyt
hG6YMcmsIrdGjmU3LpNYzqy3Zy5/gHdMChZuY9zGeG29XgWGaGadjQ8s1yFkjc3vqYUDI7W4SmJoTD14gP9Fj4IHMQjwULjdv2ffng
ceoEDLB8aoygHyhHCwkOWJhHwO7NALifA6whqNpbCxGNbYK0lyYbmEwdKQdEd3JOTBwHVFYmpS26epHi5hIh24lF8R2oYWQdOwU7J/
fJxMjLAp0+zTBlCyP6TDP6LiLnk6cUp/q/XEFv1JbnjULCBAynFXohsj1+ztjvGaQG91BQO6aFouUDoeVchdBLpS0Iq2d2MlaIvSvl
kMyGh5FIVCYAPlOMN0gAFbTfMQwwMU3zKmS4dGPHa0SnyQqCQ9TrX8fK8tnWBZY2c1UvLYkueDlX3JL1s+YnJOMPpd6ft5/mZUI8ce
e7iQZcSXhSfTLjsKSbvK/vkz8lB0M0oFSs7NzGNgHGsOn0FHITyeSEbLQb1TEJ5C+hmGZnneINWkD32TKeNVPWxKRANQPQvRFGF2FB
vN3jED12c5XqFlMC6AjO3MmaP2auRMNtPDDzl0GuLkp2T5eBq+1LZPIuV2iZ0qpbwvscslRRjB+LMcCpGCW1dfXcOBftc3mysf9Gy/
RjvqOOXnSIXoynJ6ZN+kyhbw0PEIhr35+lOsZcaxFoGyx/CML7y09THQ8W9svP355hsfD268CrTP1tWPtj64NLjy9OYn1wY/fl7Q8R
jg8crNay9svvLJ4GWMWs6qrkzZO/Z730Ue8FAbFgFuNDuCkOXtVqAs4btbRrJQxJb0FdBZSeg4USn1NiM1Z8WZE/oup2FdjNJ2cqpW
0l2kB0inlp2cUavVkjqGhuPqbi0it3vEfNMju2gGvwVG8gSJoLxT64sbpplNfbeySW9LybmVGepEC9D2jT94n8VETSzZTFTLddbcUh
GCLIalJTxoYR8iEBZey2h2jToBkfTjA0MK2upWZ0xSLji/gdG5I9OLwYc/vnnjJ8yE5ilKSvO37CA3eDxx4OgQ3fEuZfjs0oGSzMgy
MryKw7WJRXdS5+cLzso2lZyC18P4zQnOHskdolHufLFUWIHbWCsEQbEqPKKxgnRLQ3mc5ROxPIaUdVN7hUvFbkJne4SzUqaogoKnJh
mPKZNx4xSY8D02XwYeuNHa21sCvq23GlzoNfYFvQC+4+XlXgzItNdo7YNEyDh/obcaLjZ6jb3dB3r1drV3odPpJe1O7/utZfgvXO61
mstYpNVbjpZ6wQX4p3Ox02vVluD2iHi1aVxphXu5OMwAKCaCfqFDimPIRJ1cImhgwmKsMJljgSvaQku/1Jqz/zr3TFfS6aImbYgh/H
Cscu/iuaLQl7iBGj0YhnyUg3RLaqCUI4Z5N8aTnqgDgWhuib7H2mtObBdMKkfJuVrU1l7flTO7mpR9Ou4fLREItyERgfYriKKbcitu
Ff2smILc/1wB4JhMBwGU8S9AM5l47KM4BgEnAljTH4BsK1bKxY4RcI2vHLdxjgywjxs9T3/wPNBPOBL5zfHFZTcH54futA4rk9maYn
Z1dd3ZLcCpo6gEcPAoYkNzWYyoRd5ioyWaNRzC/Jb58rQi5FwUpwUObsEYAl+uDowINeJMKEEiTl0EDrQILyQ1cnxjXhh6+x12nbk5
E/QcyzuxRMeldu6UZ2jPyfXDA+QYf1oUiVaPY4vg4hwergW+gPktkE4bxl+r5Z3B6fLcxILrDCSqlYSyt54iq5pRWIxiavzArrppyK
2u9/3+kOA95NpAuncIm7UWeujjeLQpac+wYGMUwZXIRpxU0IrGlhK6l3Sb699P2Iq7tobOsjkihFB4s0ko5ZE/Pu/fYZRdIzSu6dzf
iJ6bU6Jvj0Xl4rANIs6715sY3yP/+HeBAnAMOVTHduxVMSY0ulCe/feNT4jQZE7y3u3Gdfzkw8dOWAG5ifO49ealrfcub752Db4xHP
LVpzffvlzIHQPeNntYdjMi0skniLYqNlNN2+K7sW6WlQl1MQTc65ERYUfdLyWK7qrhvaYf3ZgMUgk53ttMUzduiqhrOJUHvAn1TTGo
to9Cpe/cK0/feucP2QbNlusVETTLPMoFnCkeBBx/xZ4qv36gO1aeOPwbts+xeQSMsCTjTYhQgPaBwC7LVSHNMG3VnEhcZjn/7p0PgY
XRwt4cCDH8dkn2BzYla5DWI6FScuKBd42xKHxDuFdI3KFgpsJ9H3VIaSnPTcJnGC8mYmfXpJKrIY6mrxK3fQodG0gfV8HF4kSJv6th
VOcq3hjFLfMFJrfcFp0gFb3cngjkED2N4xsBNVbhRYO65xroekWSXP2h0d0YpBRkMR8RGQaGEdu9GlxGVNs5oAon9QyneOuZANp30S
M9HAnSjyYDKee6UgnX8olGLxI1691RpBnPjfROZL/L9S1uniswswxf+SGARb4Z9VNWMYIBy6RYceT4UwT6NVhTI+SvLEPROjlo0JxM
M0L/3jVMavSXzU8CsBfz6TNB1NfsjZPSn1nxFO5SVZZ0yP9rEFNC492kpiS9VKH2JAcJ33n8I8Y8uIBaJQX5eShpwTQAb5bYGulR8j
JTINULKEN/T4jHCtm5rY2P6MJZHUATVPG4lVxxFjGFE7Al3YOw5Ce+RLX4GI7xaNxuVEQW0mCFHbXELElmS5RlttQfEvxO4JcwrLFz
LBHNJ2XevCOnXCSRZK9cO75WN978cPOt3wyu/GzrnQ/Sj8kt5gVSOHmpHkNz4ioQYy6ru34iHavMQnlEd3RWooRjGHH0N0F2pLQb8N
mJvY3hPkiUjegeV7/abSdoNimQII2X/Ky6m+jxFSiQPjtOFIZKTboDjc3VrDZZkEupKofHo3I+u2vCZvx+2oUVbSrrqRUzdpSXBCZN
eFBhcLmOMsPyM+w834syvn3pkv2CJ2iXkr4WmXL5q22udEKVmgkvcDJtuqkqAKSmAS2pxq1wWAOUj9X15jhrUpSd0F2EvRAhdjsnR7
TAGG5kjhopmV2idCQCTti0SsOR+XfkYGCYj570e5MS8anlVvOcJoFXRZwmkb8w9AzStPkMFhhSme5gQYIALwAo8WUeJJoxHC/y1DZu
cA4EdLg+FW9Pf46KLeQQ1dlkzf9jovp2yOqdE9bEM/H9IeTUisL+RhgoFUVUYMUpm9hN0evY4ngGnhUYhFGjwm5y/6hqJa81Ezy2J+
ZzGpHkvUJcjPJ3ju3zMDHr/xaJnGaTEet+rUnGNqr5Oz4zOyTUTZBCBtqQZJl0u6SRkfLSz1gksPWlSSUJ78gBYt/RhuE5TZcFWRiR
CkfWw58GKwOBieplizqD82SSPF5mocy72iCIS6hCyQEP1cuMoi0nfHOqfGxQgHL29LHDcaMVN/GkkNE2lRDUI1LEgnLM221bU5h23e
Bt80IIixkYpIng4az6fmmb61KGcTWvS3/YQKVWLvWD+OJYLU0qIEunw1+KCmKUulp6OyiEGHvkr5h6OFB4m4eB3MUlBW4abNiKkpzx
sr01sZaqFCO2c3hZAYBWdMbk7U1Wtp0+YuZDiCq1wwcQQVbd/hsIZt7+y8bOiYWzJ2bPnjp18vQZkkiK2+vt64PrL6F+8ytXN56/nE
00SOVgGwjU+wSNCwmHlXqCpAOhW2Wp/eJbm69cKxC6XArbZP9KopGF3HiivAc4A6U/nXL2ombFP9V0tX5laZdp7iZ+UdxAESQJPe+X
pHa2zEfVDhnCmNTd22aOqfTB6efOsdvairdcjxeDepmGDTjT+FmWhWQV4a9WGuhSKoWMpQg+yPAmCd2UIQa1yw7eoPY3s4rSkVGu/T
e+eHnj51/CXqMHqh/98+a1TwdfvPf19ec33nl645f/ggozn7619emvt95/Cp0zPf9TVptB3ZgP/ufg49e9Y0e+uvSkdAkcNjEu19m0
DQ7q7APn2a2HiSvDqJm+R6mE4ShCUi/kYFC7fC2QYVJhV8rfmmtsNJ1pwmSYQhttkmtau6lMq55dKb9suSZDtvTamJZ2V0U7V5OSH8
u5HSE38WZ+MIUAhyimZ7JzUtPU0Ej1Dnp7xvc9IBQvuigrH8U/E0rxosO4hPEHwSzDY4EZjEKpsPXxr279/Iebb3y88fYzaWJXzI8C
39o+253YW2qaYuZCEcLW4TR018/NJwtjy6XCqO4tz0Bsylg6vQWanCQNwyJ7fMlSaVR1priMBk9Xc9HcYdIPqk0dJAADqFBZdGXPCQ
guMdQZyFuXy1p2A1VDXYWeNz56V+wDHd+CHSwkVIKAKbm6YiZi0iXBA08hcVXkM2gZavd6JunL09UjhdkBf4esScFfF00pX1ZToutJ
OYRCYbI/pCGuDw3Z7hlCppMngShbx48pw6eYFFRM9kmovL49tLK/PQmtfasrGNAI9tDrydON1LPoYwSnyvpQvR4Vk/IDu7hIxOLi5a
3Xy+AsRTHfv90hWyOWK2sOdNLcUvFdEmIu+dva0H5GYHHJmKfLG25amGhT1qV6N4U/54ygGqljYmP3v84RIB5Mwj+PLBWFR3ZsXjIK
SSN9mGNSW9Zsm8XgZTZLJ953XMiY2vTC1xjaBmGXaTdlqP+sY4xRaJRweeZiqyiq+hxQDIfCxjY+MoVTGLZrks2D+l7fcbnCkYv4uh
OUMfWuGFsH6HgjuQJKslzbZsyQhqMJC7ucRHUJbrfHsLU3b7w5+Mnljf/xzsabzw5euip2+vWntv70y60bNzZ/+/bWc0+6x0K/RWhG
mEcQ1ZgR9hU5aucrxzxQJPeQZOws3mWpnWUdmpjYvKw1HHt87tDofx8ffXBhfU9p4r7+6HwNPh7oS2VuqDX8Ar76x60vfzL44W8GHz
+/8eqnm69+OHjpj0DA3fzyR4P3nvQOPXRqdGLPXntx+ttjcqRVxx7n5zY0RjNHs54BO0ArT8k3voyJFkeKDE7sAajXQy9efPgpZeog
vr/J5zW8LykZN8HMKAOFLJQCy4XdXIZFqVjKfArk5zyWl2y3fjdv/GnzlQ+2rr638Y8/vPXOHwCuNv/ntcGVn7HlpwtXcJK48c4Kdn
Yb8GEsbXFEXrOYZLgXHDGOc0YRX2/D3ZxVxmDlRezl3MT8wOvexbj11uPuN72MPb6NDd0W85pLayibF5xbSSYP97Zv38zeN7qaAVYc
j6fyUq2Y05A3bMW6nv3t7ueoVmL8FdWG3c3k/0CQfPnSqb8WuXu37nDBLpB4dkrKwPjnnVy45o03lb7vbAL5P/Hqo0cEWBS+01g9bO
P1J2GN4N6D81xIo1a3cdqL6tTBkSp5t4frbmpKujofkXYnkKrii+5gHNd/CrdKNozbwn13MCh1hbEU8Rq2FnV3gVnNwm5zSCXWD8i4
j3s9YG13F7z/9UfPqCKyuC5u9DGnm5IYCaRb/VB0moLILPR9vySfMt2XzG3RuqQTswAMhbQmeKXdqxi0oz1w8RTRz7hLpS9dB/Qwmd
+dlT6ceIYmkGgBSLTYOCYLJFo7BYnBcx9sXLq8E5BAc06UPq3CYmPElQp59WFAMUZHsegFjJiDsYGhJTe7RQZ+BA9KiWT/xB65p7iq
uKG5Wyh2Jk4i3IUpXmZv2nRTzWlodbBOL4oT/TQqwgwWyU/Jtmi2KTSpNMZMjUXpSV/sE/88MGH/PmjpL2beQcN0FvVYU6zcFEFjlr
ccEoekgNLPnr8F2qyMoLqihdNzKYmXNbVWLHY/TKmlzDtPKIRtB+vDYJXvE9Y9yUejcKbcwxLBYYmIB8g8LNFODwtzLvmHhVhT7HZK
jyD3PkP6XDAZXMdSMoEhM5+BY4OiFjohWxs1eI1RHQkbOaIojtksydzoOW9BsCVjy75BvFdFl9VUf35W8Mr1LERgvAbbOCBK4wBz5B
LdW6UZBdCNb+J0WlvxA0dKLpYFPKazpl2azQHl3RMlE3i5CYmtKwgqWeRY31GSU0JfUxx/GM4d+4wUnnT4ZCZlj7xnol9+Cv7bpuiW
YRvKkmfhiA0pwzYFJokS+NMy4ieL0qarfkXHLAkKhdze71ipSwzP6Fz4K028AMegoVw8deiYf4a0W/gemhO9L1Dscn4rCIPaGr+E7G
zlHgG0X/GASwqA9ZD+oscSDKfpBc0aRXF+Asf6RBn4K2wnsaIfOOGJoYVuixXm0E4hLMHAENcdjdvHoBHpYMHrO4S0/RYv55cKQSbU
OXeqxfPb1zaf/HzjzQ8Hz729deNGSisd9lDqgRqLazrOPpcKVZEVybCUCn6BUyef1vihWvMtoTuv8ZQVwJT20KlNigVmRZQuqHqPwA
8ahFkCvcc/YpY6LBLSJYVvX1WQf6fK1WMEwSJQJoCmEieEt+0rydOhJ6FWUQaG8ApRcwl1HbAB+ZKChOAEThUT58YXDMdUMmXK5Dqn
VbLwhG4gDMk+OzF8x+71YN9wqVUATiPKs6wvNpndjUsNNN6OApt4o06JRw4dOQSmBSYlYQfebeNLHj/Jeq5SuIgzK8I4pWLKmsE7LZ
+RUcod57TKKSKxpdykqw4ZqAkZQFfmAZy2hlExf+UFSMWTZzRhLi/TMUZvej/GxrxjMGtAzIGIfLJGz8dQPkacHCyhfzuaHeIZKEf+
flvt6ALA4SgfglV21ylCsZadftUpKotgqjlWyk7QFRsJykw7kvX2+Ei0zUWmzT4URvEtt1qyQ0E9SlzBuNKJlnO7CNH2iKEGcBt4TA
+6lBvKx4IIAaK6r1jVAGzTXE65GDXhxoZP9ygMabM4JI6ve7dxOl9xYiXJxK/sPYFSyCfwvg/QC/BKXPNY054FJBTkFxOSVlCFeRTv
sdyx3+OXZdNCqwGuxNhbj8/zwRfW630P2CNKpCuvxDoJwBpZKgb9PgYVoiyE8/YFwJxGHCHZk3nHRs0L8fmQAQcnwii1ROlVJyQd7p
RON6KtmonpyOx3An2AHjMmSzL8ipe+ncX8K+lrGlB5P9sN33B0c0LvGG9qkt45uFMjwDRI1axGcAHhSguaLEi8J5Aje0KjGeQyBB+Q
QSg4z0/tDr49KQXIzoqp4eTrdsTHtPhAG5nOgonFXY9a4p4spN3BZvoSkgrbCBTTZbgrTeGlSJxYSDOmPJxZUVscb2psWjJDU6bYGN
V+RyhfZKebROuJ7AY5JHFOc5iZbky4HhbNiXaE/ogmG7gFU61E0g5pNWWzbJqDVortZsvbCMFZ5dw2kcL/CR1EY4nRI4ZIVatkpMFS
6On61OtEulkzrBt3zfwlPQkf9EaKTnnP2uRpHY2RkwsUEEWvslFAKKJjHIYCjpe17AiqCkQioX95UyEDb1Ondz9jYYpmf/jAk7pWMo
MOpBvysgAg970jq5DW7tk/sSerg9RqS9CxF32uIBoUNgkdEUAne438rJ5GrPGln2Uys3cAmU4VP3tHqKREGalQhuJgmCHDrVGZFbcb
jgzekzWOEaODbAvmlEavmSAsmt3J2S8g0kmhCXmpEs5LmZ3vp951d8qbvvHZ4Onn8wWQrvBcY0ZCZAaNZMV752DWWfHedQN3OuQ8g7
T0YA2MliXd5/F5zhTYmBLFWmRICX+zxm5LzPE6Q2+XFO4JC5U8PmaVvFD13BQXKvEKVTOCY/TVpWndlH0vROkFbYiJn9e3G5X0lr7u
AKQsIU5mycne0WTEoZZzclHnsNgfYlZ5s81x9KdJEsuVfyY1IuzFTHokddPKMmzaJa8XceUY+FLanuXdssqLg2milj7BY4/PBaM/YF
HtudGF9YnSffuU3ohdOQs/WqMQy4BDNpGIagUhPTUAM9ffYRfyAsYg427jmv8f0pZ5FdoI3Rlz3p3p5FvXZSYClxVEQDfTzYaVMfym
sAvfKe4Sj28cLpeiqm2HdJWMUAhqSc86d1+c8HNF9xDaoXus0hUvD5kTQsxE5hYETZt38VwGZc/ZjwUtofYGX0VjYsqkDLuZk4i3RC
h4wc94wroQ4VsUCaWlM0O0AsJUy8NhXlUZB/ygq/OFzs5E22RQd1v20ry5t975/OaXv9j6w08HH/188OYHgy8/3HzxaiFDFUEM1+jH
dSvKkRLEcIIa2YE7DWlLQwwqLZcZvbbmFmZLQ4QmrDYNu44i/uRkM717Aj26L3hUnz0HioWWaRzbfkR5ilNy1gwaU5bgN25hwaokjy
Ihh/rBOeK6Se9+fupeu7M9y34Wt3Wb5LiB954Jqiu8j37OrnH454y9kLufta3Wo7V5TmSX8qxQI0V5YLJOCi8XP97oZvBYK819dnuX
Oth8d0lPeeXaWjNoRFXtfS51icYqnHCKhbID7ozkSuVunxY0sOp2mDSo1/EJ85QCfwm8PHD3HFitGXIWXCiYnMmLbXND0OrYvd8pct
n4xTs3r/1LNpQ6puA73fA8NCHdW9qTs0RwtvsXYQeNAV35vMKom8Q24ddiHNfDwOI+BZgIT5sZGEIcb9H1tMQlyH5YOeJNewWtuXCC
/FXWbitVnI1vhCWGLX5/CDMyh49W1vYvWAx7xgo7wWcN4sctVCjcMQN4/YvB7//p5mfPbX7xvjnB7c5RPQ5qR+0IWl5a/qakjY6bpG
KGcYEOk7CaaE8gbjeGbouXtgPIvKqwQZ9dT68aobn2b+9bTPkEMBAMXxTDDl8Shs088kM7YMOxIMWD/adIEMmRQJ5Br8KvbYjUeDXz
CHmZ5zF9CKF+Of8gel6qHAOfaI+OpOtgSzeZ06bRJKnDZvApMkto7IitFGnaGG7/fdk95LglVk1Qg7hphI8d7ZE5d8ol/bmQNydqux
rXheAmm8+xijic4bfmgCkMRpcW1u/rG559RQ0/C4l5dxmWXYLH4yVCSuX2lshtVj7TUH7FrCXMOdTGsHsHvVDo4AE/KnrxXMcOYuR5
hFSeAEEE7hOeyZzUYXKFxTggDz1mnFn9hslX7iJZRqqrVgkg0sQTteZ/c0GYRtEaObsYOE+luloP2iFbW8Fg8nk6pYHEFfgui3GqsS
QTfcNElktloUtFU0pUQPqI9trnGfFKRtdQZLQrFnkWGc8AFTFBKcs0Ox8WGjJ17GTv8vkY7ye1KkK5z1kXQvy8IZI0P+gV1zMwCUVR
F6QpcsMZRWRYeWMNrPEX14U/HinSWqJIwHr2JREk0+pINbved+V0fMJ8P5VoR+9ylL7EguDM9Zwzbz1JiYvFUkEiKHkyJZoUfmDxAR
zBVlSb5rMnFl6ePT3BFFqSrnSpnWmH2twpobDx4o+33nl+4703t97/9cYvXx68+8nWp78p5KJAQG88IsJ0svOdIjPt5ZEgfjgBlovV
AH5NRFFJIYpzJUN66lqd2BymTbelKLYcakm5AlmnRWAKVzTorIXBgQkg0k8l6SvRZmFkR3MaCBa86WlPMX6kgpIFFqKE9r7UgIJRIe
sOziA/FUGlGhICR8VVE+q8QK92VontOZocSuAuvKVkkwDGw0NqLrc7dkEU3i4ds8Oxp4mXjN2fcsMNpGuq5wMbPtVLRUW13M+C7iW4
FI7yO5OkksRpHUnF8R1yH4UpNaaMq1j1pWtnd+bfjSW2XASqrq2rmLxWmvcMLB4qownXPTw2k6FTlzUXHW6WIv01Gsr/UmKNlwwJxJ
BHxFiDmfer8EXlXm6khC6HAt/CjV61A/g5IQrRzQMIqCP/M23mVITpWinda9FYrnVcBnaqRqQLYiTDtWI5XlpK0LMFO0Db7clghxMl
T2jQc92oluHRku7p/m3SwkQlZNG64r106DNB5rvpEIqXXg7uFsGbeuSbWDBjINmvokKDt2Sf6m1eOuXttP3D7YKpEqyQpqFFxQ82O3
yrzJ/GNxn9Tp5orYnYcdYEgmIKY5g493YcWK2jQLyvjErXOUw9BSnQwQg8LFQxxs9qk1yWvVyi9l6m26uxMe/RMGyZKnes5JusIIEK
SKgLbB2eYIqS0IkJl5mKiuGFsGk2F1TbcZIwVktIi7gJqwxnRTQvtADL3gmo2fa6AAuB8CRFQ74QeseOlF1njaw37yhNaknCtDF7Kl
sxNfFVnqWO6TpEM/Tzd9SPKl9x9fl31l87rIYRLsHO+kN+AmGmHV9cM3swQYs14Sm5JdTlS6ofQvsymY8dLhUiarFkdqacHxYw5no6
XMIbnp7T8nqy3J9mjUlQgTAg2VySbk6Ecd6VRfrbxKy4ZdlmK2i16vhCzWNhPdzU84WNfgAmA7ToOEI2ukYsJE07iBefUCl7WoqSmc
bnZlmOc9uFo1ANWmEx1VrqLhg7UJyuLLZ7rV4tutATPmp7QbsTVethr1vv1aMe1+5RmFp/flFKxsxmXYoyYxoqBG+w3A5aK0nRCsnr
xOA1a2aE2qVIJ9IN5XwzT2yecrvHWsqGnnbF07SxeRxIMaximrc64jdJSPdTYbPDdjvtelG47MJM3Gz4Q2FJiMJwGFoX+ISutFNbpF
IDMsoUdGzpRJ8BZIteQIAvXGbDrSUAu2471OrPhgI84VBMYwuAQgL9t9ZcDFmLguUmtBlV+Rmvg/TQEZ2YHsVjPFLA0dCxjGOcTGJX
UVsIPGBLggthHQ4xwkcnrKMtHw0GThksbBMLNBOsiamNctoJc8D+fvUKiTR9tIxEUzd4lylUEk+LSCrOCK//ThAA3YqgeOfOAyxxAA
D69KRrZBEKT3qb8xcs4U2mzve2yvSGd0IeBFuMoeN9Y+oyjhD5eTXSyeekuYOGsr1pQcGxQE0vjFNEREzu6vuSAuHcM3hLExWiZoN4
3MiseEII8X8B
"""

    static let bundledSources: [HentaiParkSourceEntry] = [
        HentaiParkSourceEntry(key: "hentaiasmr", name: "Hentai ASMR", version: "0.0.5", type: "voice", category: "asmr", file: "hentaiasmr.js", description: "中文配音与汉化同人音声，支持多轨字幕"),
        HentaiParkSourceEntry(key: "asmrhoney", name: "ASMRHoney", version: "0.0.5", type: "voice", category: "asmr", file: "asmrhoney.js", description: "中文与多语 ASMR 音视频，支持创作者和标签筛选"),
        HentaiParkSourceEntry(key: "literotica_audio", name: "Literotica Audio", version: "0.0.4", type: "voice", category: "asmr", file: "literotica_audio.js", description: "英语原创音声与有声故事，支持排行和搜索"),
        HentaiParkSourceEntry(key: "jasmr", name: "JASMR", version: "0.0.4", type: "voice", category: "asmr", file: "jasmr.js", description: "日语同人音声与视频，外挂字幕暂不可用"),
        HentaiParkSourceEntry(key: "asmrgay", name: "ASMR Gay", version: "0.0.4", type: "voice", category: "asmr", file: "asmrgay.js", description: "中文及汉化音声归档，支持多层目录与搜索"),
        HentaiParkSourceEntry(key: "asmrmoon", name: "ASMR Moon", version: "0.0.4", type: "voice", category: "asmr", file: "asmrmoon.js", description: "中文、日韩与英语音声归档，支持多层目录与搜索"),
        HentaiParkSourceEntry(key: "eroasmr", name: "EroASMR", version: "0.0.4", type: "video", category: "asmr", file: "eroasmr.js", description: "真人 ASMR 视频，支持浏览和搜索"),
        HentaiParkSourceEntry(key: "feedheiliao", name: "黑料网", version: "0.0.13", type: "article", category: "feed", file: "feedheiliao.js", description: "吃瓜图文，支持分类、标签、搜索与视频"),
        HentaiParkSourceEntry(key: "feedmrds", name: "每日大赛", version: "0.0.13", type: "article", category: "feed", file: "feedmrds.js", description: "吃瓜图文，支持分类、标签、搜索与视频"),
        HentaiParkSourceEntry(key: "feed51cg", name: "51吃瓜网", version: "0.0.13", type: "article", category: "feed", file: "feed51cg.js", description: "吃瓜图文，支持分类、标签、搜索与视频"),
        HentaiParkSourceEntry(key: "pixibb", name: "PixiBB", version: "0.0.10", type: "comic", category: "gallery", file: "pixibb.js", description: "Cosplay 与写真图集，支持推荐、分类与搜索"),
        HentaiParkSourceEntry(key: "xiuren", name: "秀人网", version: "0.0.9", type: "comic", category: "gallery", file: "xiuren.js", description: "工作室写真图集，支持热门、模特搜索与整套阅读"),
        HentaiParkSourceEntry(key: "pornpics", name: "PornPics", version: "0.0.12", type: "comic", category: "gallery", file: "pornpics.js", description: "国际写真图集，支持评分榜、热门、搜索与整套原图阅读"),
        HentaiParkSourceEntry(key: "cosplaytele", name: "CosplayTele", version: "0.0.7", type: "comic", category: "gallery", file: "cosplaytele.js", description: "Cosplay 写真图集，支持热门、角色搜索与整套阅读"),
        HentaiParkSourceEntry(key: "nudecosplay", name: "NudeCosplay", version: "0.0.7", type: "comic", category: "gallery", file: "nudecosplay.js", description: "Cosplay 写真图集，支持总热门、月热门与周热门"),
        HentaiParkSourceEntry(key: "danbooru", name: "Danbooru", version: "0.0.9", type: "comic", category: "illustration", file: "danbooru.js", description: "二次元图片图集，保留站内安全、擦边与 R18 分级"),
        HentaiParkSourceEntry(key: "yandere", name: "yande.re", version: "0.0.11", type: "comic", category: "illustration", file: "yandere.js", description: "成人插画图库，支持评分排序、搜索与原图"),
        HentaiParkSourceEntry(key: "gelbooru", name: "Gelbooru", version: "0.0.12", type: "comic", category: "illustration", file: "gelbooru.js", description: "成人美图画廊，支持评分排序、搜索与原图"),
        HentaiParkSourceEntry(key: "ehentai", name: "E-Hentai", version: "0.0.26", type: "comic", category: "doujin", file: "ehentai.js", description: "历史最悠久的画廊站，标签体系完善；登录后可切换里站 ExHentai"),
        HentaiParkSourceEntry(key: "jm", name: "禁漫天堂", version: "0.0.18", type: "comic", category: "doujin", file: "jm.js", description: "中文本子与韩漫资源丰富，支持连载分话、自动切换线路与图片还原"),
        HentaiParkSourceEntry(key: "nhentai", name: "nhentai", version: "0.0.14", type: "comic", category: "doujin", file: "nhentai.js", description: "海量同人志，官方 API，支持标签语法与语言过滤"),
        HentaiParkSourceEntry(key: "wnacg", name: "绅士漫画", version: "0.0.9", type: "comic", category: "doujin", file: "wnacg.js", description: "汉化漫画与图集，支持多话合集和自动切换线路"),
        HentaiParkSourceEntry(key: "pica", name: "哔咔漫画", version: "0.0.16", type: "comic", category: "doujin", file: "pica.js", description: "分区丰富的老牌漫画社区，支持多话连载（需要账号）"),
        HentaiParkSourceEntry(key: "hanime1", name: "Hanime1", version: "0.0.13", type: "video", category: "anime", file: "hanime1.js", description: "里番、泡面番与 3D 动画，支持多清晰度在线播放与下载"),
        HentaiParkSourceEntry(key: "hanime", name: "Hanime.tv", version: "0.0.11", type: "video", category: "anime", file: "hanime.js", description: "里番目录、排行与搜索；支持应用内多清晰度播放"),
        HentaiParkSourceEntry(key: "rule34video", name: "Rule34Video", version: "0.0.12", type: "video", category: "anime", file: "rule34video.js", description: "同人动画与游戏角色短片，支持评分榜、搜索和多清晰度 MP4"),
        HentaiParkSourceEntry(key: "iwara", name: "Iwara", version: "0.0.8", type: "video", category: "anime", file: "iwara.js", description: "动画与创作视频，支持搜索、分级与多清晰度播放"),
        HentaiParkSourceEntry(key: "hentaihaven", name: "HentaiHaven", version: "0.0.6", type: "video", category: "anime", file: "hentaihaven.js", description: "里番目录、搜索与 HLS 播放"),
        HentaiParkSourceEntry(key: "missav", name: "MissAV", version: "0.0.16", type: "video", category: "jav", file: "missav.js", description: "真人成人视频，支持多清晰度播放与安卓离线下载"),
        HentaiParkSourceEntry(key: "jable", name: "JableTV", version: "0.0.11", type: "video", category: "jav", file: "jable.js", description: "JAV 视频，支持热门、搜索与 HLS 播放"),
        HentaiParkSourceEntry(key: "av123", name: "123AV", version: "0.0.15", type: "video", category: "jav", file: "av123.js", description: "JAV 视频，支持推荐、热门、搜索与 HLS 播放"),
        HentaiParkSourceEntry(key: "supjav", name: "SupJav", version: "0.0.13", type: "video", category: "jav", file: "supjav.js", description: "JAV 视频，支持热门、搜索与多线路播放"),
        HentaiParkSourceEntry(key: "pornhub", name: "Pornhub", version: "0.0.16", type: "video", category: "adult", file: "pornhub.js", description: "综合成人视频，支持推荐、搜索和多清晰度播放"),
        HentaiParkSourceEntry(key: "xvideos", name: "XVideos", version: "0.0.13", type: "video", category: "adult", file: "xvideos.js", description: "综合成人视频，支持排行、搜索和高清播放"),
        HentaiParkSourceEntry(key: "xhamster", name: "xHamster", version: "0.0.4", type: "video", category: "adult", file: "xhamster.js", description: "综合成人视频，支持推荐、搜索和多清晰度播放"),
        HentaiParkSourceEntry(key: "porn91", name: "91视频", version: "0.0.16", type: "video", category: "adult", file: "porn91.js", description: "成人视频社区，支持推荐、搜索和原画播放"),
        HentaiParkSourceEntry(key: "spankbang", name: "SpankBang", version: "0.0.15", type: "video", category: "adult", file: "spankbang.js", description: "综合成人视频，支持推荐、搜索与多清晰度MP4；可能需浏览器确认"),
        HentaiParkSourceEntry(key: "eporner", name: "Eporner", version: "0.0.12", type: "video", category: "adult", file: "eporner.js", description: "成人视频目录、搜索与多清晰度 MP4"),
        HentaiParkSourceEntry(key: "thumbzilla", name: "Thumbzilla", version: "0.0.12", type: "video", category: "adult", file: "thumbzilla.js", description: "成人视频，支持热门、搜索和多清晰度 MP4 播放"),
        HentaiParkSourceEntry(key: "ixxx", name: "iXXX", version: "0.0.21", type: "video", category: "adult", file: "ixxx.js", description: "综合成人视频搜索，常见来源优先原生播放，其他来源使用网页播放"),
        HentaiParkSourceEntry(key: "tubesafari", name: "TubeSafari", version: "0.0.11", type: "video", category: "adult", file: "tubesafari.js", description: "综合成人视频搜索，常见来源优先原生播放，其他来源使用网页播放"),
        HentaiParkSourceEntry(key: "rouvideo", name: "肉视频", version: "0.0.3", type: "video", category: "adult", file: "rouvideo.js", description: "成人视频库，支持分类、搜索与原生 HLS 播放"),
        HentaiParkSourceEntry(key: "tikporn", name: "Tik.porn", version: "0.0.12", type: "video", category: "shortvideo", file: "tikporn.js", description: "竖屏短视频推荐，支持连续播放和搜索"),
        HentaiParkSourceEntry(key: "fyptt", name: "Fyptt", version: "0.0.8", type: "video", category: "shortvideo", file: "fyptt.js", description: "竖屏短视频，支持连续播放和搜索"),
        HentaiParkSourceEntry(key: "soop_shortvideo", name: "SOOP 短视频", version: "0.0.9", type: "video", category: "shortvideo", file: "soop_shortvideo.js", description: "韩国性感舞蹈与比基尼短视频，按原站标签筛选"),
        HentaiParkSourceEntry(key: "shorties", name: "Pornhub Shorties", version: "0.0.10", type: "video", category: "shortvideo", file: "shorties.js", description: "竖屏短视频推荐，上下滑动连续播放"),
        HentaiParkSourceEntry(key: "swag_shortvideo", name: "SWAG 短视频", version: "0.0.8", type: "video", category: "shortvideo", file: "swag_shortvideo.js", description: "台湾与日本成人短视频，支持原生播放"),
        HentaiParkSourceEntry(key: "popkontv_shortvideo", name: "PopkonTV 短视频", version: "0.0.6", type: "video", category: "shortvideo", file: "popkontv_shortvideo.js", description: "韩国主播短视频，支持推荐、分页与 MP4 播放"),
        HentaiParkSourceEntry(key: "redgifs", name: "RedGifs", version: "0.0.7", type: "video", category: "shortvideo", file: "redgifs.js", description: "短视频热门、搜索与 MP4 播放"),
        HentaiParkSourceEntry(key: "fansly", name: "Fansly", version: "0.0.16", type: "video", category: "shortvideo", file: "fansly.js", description: "匿名可看公开短视频；敏感内容需登录"),
        HentaiParkSourceEntry(key: "huangdou", name: "黄豆短剧", version: "0.0.13", type: "video", category: "aiDrama", file: "huangdou.js", description: "AI短剧与漫剧，支持分类、排行、搜索和分集播放"),
        HentaiParkSourceEntry(key: "drama91", name: "91短剧", version: "0.0.13", type: "video", category: "aiDrama", file: "drama91.js", description: "AI短剧、漫剧与视频，支持推荐、分类、搜索和分集播放"),
        HentaiParkSourceEntry(key: "huangguo", name: "黄果短剧", version: "0.0.16", type: "video", category: "aiDrama", file: "huangguo.js", description: "AI短剧与漫剧，支持分类、排行、搜索和分集播放"),
        HentaiParkSourceEntry(key: "rouvideo-drama", name: "肉视频短剧", version: "0.0.3", type: "video", category: "aiDrama", file: "rouvideo-drama.js", description: "AI短剧，支持推荐、搜索和分集播放"),
        HentaiParkSourceEntry(key: "koreanbj_recording", name: "KoreanBJ.club 录播", version: "0.0.10", type: "video", category: "recording", file: "koreanbj_recording.js", description: "韩国主播录播，支持热门、分页、搜索与原生播放"),
        HentaiParkSourceEntry(key: "soop_recording", name: "SOOP 录播", version: "0.0.9", type: "video", category: "recording", file: "soop_recording.js", description: "韩国性感舞蹈与比基尼录播，按原站标签筛选"),
        HentaiParkSourceEntry(key: "popkontv_recording", name: "PopkonTV 录播", version: "0.0.6", type: "video", category: "recording", file: "popkontv_recording.js", description: "韩国主播录播，支持推荐、分页与 MP4 播放"),
        HentaiParkSourceEntry(key: "camwhoresbay_recording", name: "CamwhoresBay 亚洲录播", version: "0.0.6", type: "video", category: "recording", file: "camwhoresbay_recording.js", description: "韩国、日本与中国主播录播，支持搜索和 MP4 播放"),
        HentaiParkSourceEntry(key: "stripchat_asia", name: "Stripchat 亚洲直播", version: "0.0.8", type: "video", category: "live", file: "stripchat_asia.js", description: "中国与亚洲公开直播间"),
        HentaiParkSourceEntry(key: "cam4", name: "CAM4", version: "0.0.10", type: "video", category: "live", file: "cam4.js", description: "公开直播间"),
        HentaiParkSourceEntry(key: "soop", name: "SOOP", version: "0.0.7", type: "video", category: "live", file: "soop.js", description: "韩国性感舞蹈与比基尼直播，按原站标签筛选"),
        HentaiParkSourceEntry(key: "xlovecam", name: "XloveCam", version: "0.0.9", type: "video", category: "live", file: "xlovecam.js", description: "公开直播间"),
        HentaiParkSourceEntry(key: "sinparty", name: "SinParty", version: "0.0.7", type: "video", category: "live", file: "sinparty.js", description: "自营公开直播间"),
        HentaiParkSourceEntry(key: "pixiv", name: "Pixiv", version: "0.0.15", type: "comic", category: "other", file: "pixiv.js", description: "插画与漫画社区，支持个性化推荐、排行、搜索和多页原图阅读"),
        HentaiParkSourceEntry(key: "reddit", name: "红迪", version: "0.0.17", type: "comic", category: "other", file: "reddit.js", description: "创作社区推荐、r/社区浏览与已加入社区"),
        HentaiParkSourceEntry(key: "x", name: "推特（X）", version: "0.0.28", type: "video", category: "other", file: "x.js", description: "登录后浏览推荐、关注博主与查看已关注列表"),
        HentaiParkSourceEntry(key: "myfans", name: "myfans.jp", version: "0.0.13", type: "comic", category: "other", file: "myfans.js", description: "创作者订阅，公开图片、视频及视频预览"),
        HentaiParkSourceEntry(key: "fanbox", name: "pixivFANBOX", version: "0.0.8", type: "comic", category: "other", file: "fanbox.js", description: "创作者订阅，公开目录与封面预览"),
        HentaiParkSourceEntry(key: "telegram", name: "电报", version: "0.0.13", type: "video", category: "other", file: "telegram.js", description: "频道订阅，公开预览与已有授权会话访问"),
        HentaiParkSourceEntry(key: "cool18", name: "禁忌书屋", version: "0.0.12", type: "novel", category: "novel", file: "cool18.js", description: "禁忌书屋小说版，支持精华、热帖、搜索与正文阅读"),
        HentaiParkSourceEntry(key: "book18", name: "色文网", version: "0.0.12", type: "novel", category: "novel", file: "book18.js", description: "中文长篇与短篇小说，支持推荐、搜索、目录和正文阅读"),
        HentaiParkSourceEntry(key: "canovel", name: "CA情色小说", version: "0.0.11", type: "novel", category: "novel", file: "canovel.js", description: "中文短篇与分篇小说，支持搜索和正文阅读"),
        HentaiParkSourceEntry(key: "story69", name: "69成人小说网", version: "0.0.9", type: "novel", category: "novel", file: "story69.js", description: "中文短篇小说，支持最新与分类阅读；站点无有效搜索"),
        HentaiParkSourceEntry(key: "literotica", name: "Literotica", version: "0.0.13", type: "novel", category: "novel", file: "literotica.js", description: "英文小说与系列故事，支持排行、搜索和完整正文分页"),
        HentaiParkSourceEntry(key: "lushstories", name: "Lush Stories", version: "0.0.9", type: "novel", category: "novel", file: "lushstories.js", description: "英文小说社区，支持推荐、搜索与正文阅读"),
        HentaiParkSourceEntry(key: "storiesonline", name: "StoriesOnline", version: "0.0.9", type: "novel", category: "novel", file: "storiesonline.js", description: "英文长短篇与连载小说，支持推荐、搜索与章节目录；部分正文需要登录"),
        HentaiParkSourceEntry(key: "catalog-dlsite", name: "DLsite", version: "0.0.8", type: "comic", category: "doujin", file: "catalog-dlsite.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-toranoana", name: "虎之穴", version: "0.0.6", type: "comic", category: "doujin", file: "catalog-toranoana.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-fanza", name: "FANZA", version: "0.0.12", type: "video", category: "jav", file: "catalog-fanza.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-mgs", name: "MGStage", version: "0.0.9", type: "video", category: "jav", file: "catalog-mgs.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-fc2", name: "FC2", version: "0.0.14", type: "video", category: "jav", file: "catalog-fc2.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-studios", name: "无码厂商", version: "0.0.13", type: "video", category: "jav", file: "catalog-studios.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "catalog-javmenu", name: "JavMenu", version: "0.0.7", type: "video", category: "jav", file: "catalog-javmenu.js", description: "排行榜与作品资料"),
        HentaiParkSourceEntry(key: "metadata-javbus", name: "JavBus", version: "0.0.5", type: "video", category: "jav", file: "metadata-javbus.js", description: "作品资料与磁链"),
        HentaiParkSourceEntry(key: "metadata-javdb", name: "JavDB", version: "0.0.6", type: "video", category: "jav", file: "metadata-javdb.js", description: "作品资料与磁链")
    ]
}
