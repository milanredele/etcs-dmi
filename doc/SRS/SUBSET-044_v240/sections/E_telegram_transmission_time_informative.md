# **Annex E TELEGRAM TRANSMISSION TIME (INFORMATIVE)**

For the Euroloop, a short telegram with LS = 341 data bits and a long telegram with LL = 1023 data bit is defined in accordance with [N6].

Considering the data bit rate Rd of approx. 9567.4 bit/s, the achieved number of telegrams per second is

Rd / (LS + 121 bit) 20.7 telegrams / s for short telegrams, and

Rd / (LL + 77 bit) 8.7 telegrams / s for long telegrams

which in turn yields a minimum telegram transmission time of

(LS + 121 bit) / Rd 48.3 ms for a short telegram, and

- (LL + 77 bit) / Rd 115.0 ms for a long telegram, respectively.

The required transmission time is related to both, the requirements defined by the coding strategy where 341 + 121 bits, and 1023 + 77 bits are needed to decode a short, and long Euroloop telegram, respectively, and also to the extra reception time needed to achieve availability. The required transmission time need be realated to avalibility as defined in sub-clause 5.4.4.2.

<!-- end of page 90 -->
