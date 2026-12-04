# **6 TRACKSIDE EUROLOOP SUBSYSTEM**

## **6.1 Architectural Layout**

### **6.1.1 Trackside Equipment**

The modules of the Trackside Equipment are shown in Figure 6-1. It shall consist of

- the data transmission equipment interconnecting the LEU with the LOOMO,

- the LOOMO,

- the jumper cable between the LOOMO and the Euroloop Leaky Cable, and

- the Euroloop Leaky Cable that includes its termination.

<!-- Start of picture text -->
Trackside Equipment Function Loop Modem(LOOMO) Lineside Electronic Unit(LEU)<br>Function<br>Data Interface  'S'<br>Euroloop Leaky Cable (ELC) Function = Interface<br>Interface  'CL2' to Interlocking<br>Termination + Leaky Cable 'CAL'<br>Interface  'CL3'<br>Jumper Interface  'CL6'<br>Cable Interface  'CL1'<br>Trav ell ing  D ire c tion<br>'A L 4'  Activation Signal Interface 'A L 1'  Air Gap Interface<br>End of Loop Marker (EOLM) Middle of Track<br>(not part of ELS)<br><!-- End of picture text -->

**Figure 6-1: Trackside Equipment of Euroloop Subsystem (unidirectional installation)**

An End of Loop Marker (EOLM) is by definition an Eurobalise to mark the beginning or the end of a Loop (see also SUBSET-026).

### **6.1.2 Sub-Sections**

For the definition of the Quality of Installation (QoI) two types sub-sections are distinguished:

- Type M sub-sections denote range of x-positions of the centre of the Antenna Unit function, where, from the layout point of view, the Euroloop is expected to perform with a Quality of Installation for moving trains (QoIM) according to sub-clause 6.10.9.

- Type S sub-sections denote range of x-positions of the centre of the Antenna Unit function, where, from the layout point of view, the Euroloop is expected to perform with a Quality of Installation for trains at Standstill (QoIS) according to sub-clause 6.10.9.

A Loop section is made up of any combination of Type M or Type S sub-sections. For the definition of QoI see sub-clause 6.10.9.

### **6.1.3 Arrangements**

From the constructive and functional point of view, the subsequent four (4) arrangements of ELS trackside installations should be possible.

- A Euroloop is called a _Single Euroloop_ if it consists of a single or cascaded Trackside Equipment with the same SSCode and common EOLM. Figure 6-2 shows a possible realisation of a single Euroloop arrangement.

<!-- end of page 31 -->

<!-- Start of picture text -->
Loop Modem (LOOMO)<br>Function<br>Euroloop Leaky Cable (ELC) Function from<br>Jumper LEU<br>Cable<br>Travelling Direction<br>End of Loop Marker (EOLM)<br>Function (not part of ELS)<br><!-- End of picture text -->

**Figure 6-2: Possible Realisation of a Single Euroloop Arrangement**

- A _Double Euroloop_ is an arrangement of two (2) Euroloops assigned to a single track with Loop sections at partly common x-positions, but with individually assigned different EOLMs and SSCodes. Such an arrangement may be required along a single-track, where a transmission of different Loop messages is required depending on the moving direction of the train. It should be possible that both Euroloops are simultaneously active and transmission of respective Loop messages is performed simultaneously. Figure 6-3 shows a possible realisation of a double Euroloop arrangement.

- Specific installation requirements for this arrangement are defined in sub-clause 6.10.5.

<!-- Start of picture text -->
Loop Modem (LOOMO)<br>Function<br>Euroloop Leaky End of Loop Marker (EOLM)<br>from Cable (ELC) Function (not part of ELS)<br>Jumper LEU Function<br>Cable<br>Travelling Direction Travelling Direction<br>Jumper Cable<br>from<br>End of Loop Marker (EOLM) Loop Modem LEU<br>Function (not part of ELS) (LOOMO) Function<br><!-- End of picture text -->

**Figure 6-3: Possible Realisation of a Double Euroloop Arrangement**

- In _Parallel Euroloops_ arrangements, it is possible to use Single Euroloops with different EOLMs in neighbouring tracks. Figure 6-4 shows a possible realisation of a parallel Euroloop arrangement.

<!-- end of page 32 -->

<!-- Start of picture text -->
Loop Modem (LOOMO)<br>Function<br>Euroloop Leaky Cable (ELC) Function from<br>Jumper LEU<br>Cable<br>Travelling Direction<br>End of Loop Marker (EOLM) End of Loop Marker (EOLM)<br>Function (not part of ELS) Function (not part of ELS)<br>Travelling Direction<br>Jumper<br>from Cable<br>LEU Euroloop Leaky Cable (ELC) Function<br>Loop Modem (LOOMO)<br>Function<br><!-- End of picture text -->

**Figure 6-4: Possible Realisation of a Parallel Euroloop Arrangement**

<!-- end of page 33 -->

## **6.2 Functional Requirements**

### **6.2.1 End of Loop Marker (EOLM)**

When receiving the EOLM packet, the On-board Equipment knows that it is entering / leaving a track equipped with a Loop. In unidirectional application it is possible to have an EOLM only at the entry side of a Loop (see chapter 3 of SUBSET-026 [N8]). For other arrangements of the loop(s), more than one EOLM might be required.

The End of Loop Marker (EOLM) is used to transfer particular information such as the Identification Number (NID_LOOP), the Spread Spectrum Code Number (Q_SSCODE), and the Loop direction indication (Q_LOOPDIR) from the trackside installation to the On-board Equipment. For details on the subject see sub-clause 5.2.2.1 of this documents, chapter 7 [N9] and chapter 8 [N10] of SUBSET-026.

### **6.2.2 Assignment of Spreading Code**

The SSCode assigned to the transmission of each Euroloop shall be settable for each LOOMO.

### **6.2.3 LOOMO‟s Modes of Operation**

The LOOMO shall be switchable between two (2) operating modes known as “active” (transmitting) and “stand-by” (non-transmitting) mode as introduced in sub-clause 5.2.2.3. The transition between these two modes is specified in sub-clause 6.2.4.

### **6.2.4 Activation and Deactivation of LOOMO**

The LOOMO switches between active (transmitting) and stand-by (non-transmitting) mode by the following events:

1. The signal on Interface „CL1‟ crosses a limit regarding its quality (see also sub-clause 6.3).

2. The logical state of the signal on Interface „CL3‟ changes (see also sub-clause 6.5).

3. The presence of the Deactivation Bit Pattern (DBP) on Interface „CL1‟ changes (see also sub-clause 6.2.5).

4. The presence of the activation signal on Interface „AL4‟ changes (see also subclause 6.8.2).

The precedence among the different activation and deactivation methods listed above causing a transition of the LOOMO between active and stand-by mode shall comply with the specifications given in Table 6-1.

<!-- end of page 34 -->

**Table 6-1: Order Among the Activation Methods of the LOOMO**

|**Nr.**|**Signal on Inter-**<br>**face „CL1‟ Not**<br>**Present with Suf-**<br>**ficient Quality**<br>**‟1‟ = Deactivation**|**Activation by In-**<br>**terface „CL3‟**<br>**‟1‟ = Activation**|**Detection of**<br>**“Deactivation Bit**<br>**Pattern” (DBP)**<br>**on Interface „CL1‟**<br>**‟1‟ = Deactivation**|**Detection of**<br>**Activation Signal**<br>**on Interface „AL4‟**<br>**‟1‟ = Activation**|**LOOMO in Active**<br>**(Transmitting)**<br>**Mode**<br>**‟1‟ = Transmitting**|
|---|---|---|---|---|---|
|1|„1‟|„X‟|„X‟|„X‟|„0‟|
|2|„0‟|„1‟|„X‟ („0‟)|„X‟|„1‟ (Telegram)|
||„0‟|„1‟|„X‟ („1‟)|„X‟|„1‟ (DBP transm.)|
|3|„0‟|„0‟|„0‟|„0‟|„0‟|
|4|„0‟|„0‟|„0‟|„1‟|„1‟|
|5|„0‟|„0‟|„1‟|„X‟|„0‟|

The minimum deactivation duration shall equal the duration required for the transmission of 255 data symbols on Interface „CL1‟ irrespective of the cause or method used for deactivation.

### **6.2.5 Deactivation Bit Pattern**

If the LOOMO is in the active mode caused by the Activation Signal on Interface „AL4‟, it shall change to the stand-by mode upon receiving a sequence of more than 255 data symbols of logical value one (1) from Interface „CL1‟ (row 5 of Table 6-1).

The deactivation of the LOOMO shall be disabled on the first logical zero (0) value on Interface „CL1‟. Hence for an uninterrupted deactivation the “Deactivation Bit Pattern” (DBP) shall be repeated continuously by the LEU.

<!-- end of page 35 -->

## **6.3 Interface 'CL1' - Up-link Data from LEU to LOOMO**

### **6.3.1 Overview**

The Interface 'CL1' is located at the output of the Lineside Electronic Unit (LEU) as shown in Figure 6-5. The selected type of transmission line between LEU and Loop Modem (LOOMO) as well as the line receiver and line decoder corresponding to the selected type of transmission line shall be a part of the ELS. The type of the transmission line determines the possible distances between the LEU and the LOOMO. This guarantees correct transmission of the Euroloop telegrams from the LEU to the LOOMO.

<!-- Start of picture text -->
Euroloop Subsystem<br>Loop Modem (LOOMO)<br>(ELS) Function Interface ´CL2´<br>Function<br>Lineside Transmission Line Interface ´CL3´<br>Electronic Function<br>Interface Binary Interface ´CL6´<br>Unit ´CL1´ Line Data (D) Loop<br>(LEU) Receiver Modulator Interface ´CAL´<br>Function Function<br><!-- End of picture text -->

**Figure 6-5: Data Transmission between LEU and LOOMO**

The telegram structure of Interface 'CL1' of the LEU is related to the Interface „C1‟ of the Eurobalise (see SUBSET-036 [N6]).

### **6.3.2 Data Rate**

The data rate Rd on the Interface 'CL1' shall be

### **Rd = 9.5674 kHz ±70 ppm** .

### **6.3.3 Telegram Lengths**

For the Euroloop, a short telegram with LS = 341 data bits and a long telegram with LL = 1023 data bit shall be used in accordance with [N6].

### **6.3.4 Coding Requirements**

### **6.3.4.1 Barker and Line Coding**

Every data bit of the Euroloop telegram shall be further encoded with an 11 bit Barker code and subsequently Differential Bi-Phase-Level (DBPL) line coded as follows:

### **- Step 1:** Barker Coding

Each telegram data bit shall be encoded in 11 chips according to a Barker code (Barker-chips). As a consequence the Barker chip rate

### **RBC = 1/TBC = (Rd·11)**

is 11 times the data rate Rd. The symbol TBC denotes the duration of a Barker chip.

- A logical 1 data bit shall be encoded as 11100010010 Barker chip sequence.

- A logical 0 data bit shall be encoded as 00011101101 Barker chip sequence.

<!-- end of page 36 -->

### **- Step 2:** Line Coding

The Barker chip sequences shall be DBPL encoded according to Figure 6-6 and the description below.

- The DBPL encoded Barker chips show a change of level at the centre of every chip period.

- A logical 1 is represented by a level change at the beginning of the chip period.

- A logical 0 is represented by no level change at the beginning of the chip period.

This coding results in a polarity independent signal. Therefore, interchanging the two signal wires does not affect data transmission.

<!-- Start of picture text -->
Bin. Data 1 0<br>Barker Chips 1 1 1 0 0 0 1 0 0 1 0 0 0 0 1 1 1 0 1 1 0 1<br>Line Signal<br>T<br>TBC<br>TData<br><!-- End of picture text -->

**Figure 6-6: Differential Bi-Phase-Level Coding Scheme**

The resulting signal shall appear on the Interface 'CL1'.

### **6.3.5 Functional Requirements**

Accidental short circuit for infinite time to the signal of Interface 'CL1' shall not permanently damage any connected equipment.

### **6.3.6 Handshaking and Re-Sending**

No handshaking shall be performed on Interface 'CL1'.

### **6.3.7 Eye Diagram**

The signal on Interface 'CL1' into a resistive 120 Ω load shall fulfil the requirements according to Figure 6-7 and Table 6-2. The shaded areas constitute a mask into which the signal shall not enter (considering the actual mean data rate and the actual V2 signal level).

<!-- end of page 37 -->

<!-- Start of picture text -->
TBC<br>T<br>Time  t<br>TR TF Tj<br>V1 V2<br><!-- End of picture text -->

**Figure 6-7: Transmit Pulse Shape Measured into a Resistive 120 Load**

The electrical parameters of Interface 'CL1' shall be in accordance with Table 6-2 and Figure 6-7.

**Table 6-2: Electrical Interface 'CL1' Specifications**

|**Parameter**|**Specification**|**Conditions**|
|---|---|---|
|Return Loss|> 6 dB|within frequency range 50 kHz<br>to 250 kHz into the ELS<br>Nominal Impedance Z = 120|
|Transmit peak-to-peak<br>voltage|V2max= 18.0 Vpp<br>V2min<br>= 14.0 Vpp<br>V1<br>= 0.6·V2|into 120<br>resistive load<br>Shall not be DC coupled.|
|Eye diagram|According to Figure 6-7 with<br>TR= 500 ns and TF= 325 ns.|into 120<br>resistive load|
|Rise and fall time|> 100 ns|10% to 90% with 120<br>resis-<br>tive load|
|Half of Barker chip duration|T = actual TBC/2|averaged over > 1 s.<br>(see also sub-clause 6.3.4.1)|
|Overall tolerance for super-<br>position of jitter and inter-<br>symbol interference|Tj< 0.5<br>s|into 120<br>resistive load|

<!-- end of page 38 -->

## **6.4 Interface „CL2‟ – Error Indication of LOOMO**

Interface „CL2‟ is optional. It shall indicate the error status of the LOOMO. If the error status indicates the occurrence of an error, the LOOMO shall change to the stand-by mode (not transmit an up-link signal on Interface „CAL‟).

This interface shown in Figure 6-7 shall be made up of a switch which

- is closed (low impedance) if no error has been detected within the LOOMO.

- is open (high impedance) if an error has been detected within the LOOMO.

The control input of this switch shall be galvanically separated from the working contact of the switch.

Additionally, the specifications detailed in Table 6-3 shall apply.

**Table 6-3: Interface „CL2‟ Specification**

|**Parameter**|**Value**|**Condition**|
|---|---|---|
|Max. switching capacity|1 A|at<br>30 VDC, DC Resistive Load|
||0.2 A|at<br>100 VDC, DC Resistive Load|
||1 A|at<br>300 VAC, AC Resistive Load|
|Max. contact resistance or|200 m|at<br>5 VDC|
|Min. load current|10 mA||
|Delay between occurrence of error within<br>LOOMO and high impedance state of corre-<br>spondingrelaycontact.|1.0 s||

Note: product specific values might apply

<!-- Start of picture text -->
Interface ´CL2´<br>from         Loop Modem<br>Interface ´CL3´<br>Interface           (LOOMO)<br>´CL1´            Function<br>Interface ´CL6´<br>Interface ´CAL´<br><!-- End of picture text -->

**Figure 6-8: Error Indication Interface „CL2‟ of LOOMO**

<!-- end of page 39 -->

## **6.5 Interface „CL3‟ – External Activation of LOOMO**

This interface shall allow an external activation of the LOOMO.

This interface shall be made up of a switch which has to be closed (low impedance) to activate the LOOMO. The control input of this switch shall be galvanically separated from the working contact of the switch. The switch can be placed outside the LOOMO (see Figure 6-9).

The control signal is application specific. The type of the switch and the cable between the switch and the LOOMO is supplier specific.

The specifications stated in Table 6-4 shall apply.

**Table 6-4: Interface „CL3‟ Specifications**

|**Parameter**|**Value**|**Condition**|
|---|---|---|
|Current I3|4 mA<br>I3<br>50 mA|Contact closed|
|Voltage U3|3 V<br>U3<br>30 V|Contact open|

<!-- Start of picture text -->
Interface ´CL2´<br>I3<br>from         Loop Modem<br>U3 Interface ´CL3´<br>Interface           (LOOMO)<br>´CL1´            Function<br>Interface ´CL6´<br>Interface ´CAL´<br><!-- End of picture text -->

**Figure 6-9: External Activation Interface „CL3‟ of LOOMO**

## **6.6 Interface „CL6‟ – External Power Source of LOOMO**

The LOOMO uses an external power source. The power supply is assumed to be in accordance with [N3].

The LOOMO shall not consume more than 150 VA.

<!-- Start of picture text -->
Interface ´CL2´<br>from         Loop Modem<br>Interface ´CL3´<br>Interface           (LOOMO)<br>´CL1´            Function<br>Interface ´CL6´<br>Interface ´CAL´<br><!-- End of picture text -->

**Figure 6-10: External Power Source Interface „CL6‟ of LOOMO**

<!-- end of page 40 -->

## **6.7 Interface „CAL‟ - Up-link Data from LOOMO to ELC**

### **6.7.1 Overview**

The Interface „CAL‟ is located between the LOOMO and the Jumper Cable. The Jumper Cable interconnects the LOOMO with the Euroloop Leaky Cable (ELC). This is shown in Figure 6-11.

<!-- Start of picture text -->
Loop Modem (LOOMO) Function Transmission<br>Interface Lineside<br>Line Function<br>Loop Modulator Line Receiver 'CL1' Electronic<br>Function Function Unit (LEU)<br>Interface 'CAL'<br>Jumper Cable<br>Termination<br>Activation Signal<br>Euroloop Signal Euroloop Leaky Cable (ELC) Function<br><!-- End of picture text -->

**Figure 6-11: Signal Transmission between LOOMO and ELC**

The LOOMO shall contain a Line Receiver function and the Loop Modulator function.

### **6.7.2 Line Receiver Function**

The Line Receiver function shall decode the received signal. This includes the removal of the Differential Bi-Phase-Level (DBPL) encoding and the Barker code from the data stream received from the Interface 'CL1'. The obtained recovered binary data stream shall be fed to the Loop Modulator function.

When the LOOMO can not receive a signal with sufficient quality from Interface 'CL1', it shall be deactivated within a time frame of **tdact 100 ms** .

### **6.7.3 Loop Modulator Function**

### **6.7.3.1 General**

The Loop Modulator function shall modulate the recovered binary data stream onto the centre frequency fc using the Direct Sequence Spread Spectrum (DSSS) modulation scheme, and data is locked to the chip clock of the spreading code. Each binary data symbol shall be Differential Binary Phase Shift Keying (DBPSK) modulated with a complete period of the spreading code, the socalled SSCode (see Annex F). The result is a polarity independent spread spectrum modulated data stream.

The DSSS modulation function and coding function shall be performed according to the principles shown in Figure 6-12. These principles provide a detailed functional description of the DSSS modulation and coding scheme in the form of a block diagram (Figure 6-12) and a timing diagram (Figure 6-13). The block diagram does neither stipulate a mandatory way to realize the DSSS modulation, nor the coding scheme. Various arrangements of such a modulator may be used to generate the required signal.

<!-- end of page 41 -->

As indicated in Figure 6-12, the Binary Data D, the Differential Data DD, the Recovered Data Clock DCK, the Chip Clock CCK, the Chip Sequence CHS, and the Modulated Chips MCH are all synchronous to each other but the Raw Carrier RC and the Raw Signal RS are not.

The signals indicated in Figure 6-12 are provided in Figure 6-13 for a simplified example of a 7- chip-SSCode of the sequence (1, 1, 0, 0, 1, 0, 1). In reality the code length Nc is much larger (see sub-clause 6.7.3.3).

<!-- Start of picture text -->
from<br>Interface<br>'CL1' DBPL Barker<br>Decoder Decoder<br>Function Function<br>Local<br>Phase Locked Loop (PLL) Function Oscillator<br>Function<br>13.5 MHz<br>Recovered Data Clock (DCK) Chip Clock (CCK)<br>Raw Carrier<br>Chip (RC)<br>BinaryData(D) DifferentialModulator SSCodeSet GeneratorSSCode Sequence(CHS) ModulatorDSSS Mod.Chips ModulatorBPSK Signal(RS)Raw PowerAmplifier TransmitFilter LoopSignal (LS)to ELC<br>Function Function (EXNOR)Function (MCH) (EXNOR)Function Function Function Interface<br>'CAL'<br>Diff. Data (DD)<br><!-- End of picture text -->

**Figure 6-12: Principles of DSSS Modulator: Functions Associated with Modulation (Informative)**

<!-- Start of picture text -->
D<br>DCK<br>DD<br>CCK<br>CHS<br>MCH<br>RC<br>RS<br><!-- End of picture text -->

<!-- Start of picture text -->
t<br><!-- End of picture text -->

**Figure 6-13: Signals Associated with DSSS Modulation (Informative)**

### **6.7.3.2 Differential Modulator Function**

The data D shall be converted to Differential Data DD before used for modulation. The output DD of the differential modulator shall toggle with every clock pulse of the Data Clock DCK only if data input D is low.

### **6.7.3.3 SSCode Generator Function**

The start and period of the spreading code sequence (SSCode) shall coincide with the corresponding data symbols to be coded (see Figure 6-12 and Figure 6-13). The implementation of the SSCode generator shall perform the same function as proposal in Figure 6-12.

### **6.7.3.4 Chip Rate and SSCode Length**

The chip rate Rc shall be Nc times the data rate Rd (see sub-clause 6.3.2). The number Nc of chips of each SSCode, the so-called code length, shall be Nc = 472.

<!-- end of page 42 -->

**Rc = Rd · Nc** (approx. 4.5 Mchip/s).

The sixteen (16) available SSCodes are specified in Table F- 1 Annex F.

<!-- end of page 43 -->

### **6.7.3.5 DSSS Modulation Function**

The DSSS modulator shall Binary Phase Shift Keying (BPSK) modulate a complete SSCode sequence of length Nc onto each Differential Data DD symbol. Hence, the duration of the DD symbol shall coincide with the duration of an SSCode period.

The Chip Sequence CHS signal in Figure 6-13 shows a section of an SSCode sequence. This BPSK modulation might be implemented using an EXNOR. The result is the Modulated Chip sequence MCH (see Figure 6-13).

### **6.7.3.6 BPSK Modulator Function**

The BPSK Modulator shall modulate the Raw Carrier RC with the Modulated Chip Sequence MCH. Depending on the value of the Modulated Chip sequence MCH the Raw Carrier RC shall be either inverted (180 degree phase shifted) or not inverted. In Figure 6-12 this BPSK modulation is implemented by an EXNOR which combines the Raw Carrier RC with the Modulate Chip sequence MCH. The result is the Raw Signal RS.

### **6.7.4 Maximum Time Interval Error**

The Maximum Time Interval Error (MTIE) of the modulation signal (MCH, see Figure 6-12 and Figure 6-13) which was used to modulate the carrier (see Figure 6-12) shall be within any observation interval tob

### **MTIE < tob · 70 ppm + 40 ns** .

The MTIE shall be measured by analysing the output signal at Interface „CAL‟ (see SUBSET-103, [N5]).

<!-- Start of picture text -->
Data Rate Variation (MTIE)<br>ns<br>120<br>100<br>80<br>60<br>40<br>20<br>MTIE = 40 ns + tob ּ 70 ppm<br>0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.0 1.1 1.2 1.3 1.4 ms<br>Observation Interval tob<br><!-- End of picture text -->

**Figure 6-14: MTIE of the Modulation Signal**

<!-- end of page 44 -->

### **6.7.5 Raw Carrier**

The centre frequency fc of the Euroloop signal in the air gap shall be

### **fc = 13.54750 MHz 30 ppm.**

The Single Sideband (SSB) phase noise shall comply with Figure 6-15. For the purpose of measuring this SSB phase noise at Interface „CAL‟ it shall be possible to switch the modulation signal (e.g. the Modulated Chip sequence MCH, see Figure 6-12) off.

<!-- Start of picture text -->
60<br>70<br>80<br>-86dBc @ 10kHz<br>90<br>100 -108dBc @ 100kHz<br>-115dBc @ 300kHz -115dBc @ 10MHz<br>110<br>120<br>130<br>140<br>0.01 0.1 1 10<br>Noise Power Density [dBc/Hz]<br><!-- End of picture text -->

Frequency [MHz]

**Figure 6-15: Single Sideband (SSB) Phase Noise of the Raw Carrier**

### **6.7.6 Quality of LOOMO‟s Output Signal**

The quality of the LOOMO‟s output signal s(t) on Interface „CAL‟ is defined by the Bit Error Ratio, the unintentional Amplitude Modulation and the modulation distortion.

The Bit Error Ratio shall be <10<sup>-5</sup>

The unintentional Amplitude Modulation shall be ≤ 7%

The modulation distortion is defined by the magnitude of the Complex Correlation Function CCF( ) of the normalised signal scb(t) with the SSCode c15(t).

- The output signal s(t) of the LOOMO shall be generated using

- only data symbols of logical ones (“1”) values and

   - the test SSCode number 15 as defined in Table F- 1 of Annex F.

- scb(t) shall be sampled over an interval Tsc, where Tsc = floor(2 Td/ + 1).

- scb(t) shall be the normalised complex base-band signal of s(t).

<!-- end of page 45 -->

- The normalisation of scb(t) shall be with respect to the maximum amplitude of )t(s at the end of the SSCode chip period<sup>1</sup> .

c15(n ) shall be the test SSCode number 15<sup>2</sup> as defined in Table F- 1 of Annex F sampled over one period of the SSCode, i.e. the duration Td of a data symbol. Its amplitude shall take on the values +1, or –1 provided the corresponding chips in Table F- 1 takes on the logical value “1”, or “0”, respectively. denotes the time delay relative to the peak of the magnitude of CCF( ). Let CCFi( n· ), and NCFi( n· ) denote, respectively, the i<sup>th</sup> (i {1, 2, , Ng}) measurement of CCF(n· ), and NCF(n· ) with

NCF( n· ) is subsequently referred to as the Normalised Correlation Function (NCF).

The quality of LOOMO‟s output signal s(t) shall be such that the average over Ng = 5 different measurements

- of CCF( n· ) complies with

- of the magnitude NCF n Δ of the Normalised Correlation Function NCF n Δ complies simultaneously with all specifications detailed in Table 6-5 and Figure 6-16.

> 1 The amplitude of signal s(t) might show a ringing at the beginning of a data symbol period. To avoid normalising scb(t) with respect to largest amplitude of this ringing, the normalisation of scb(t) shall take place with respect to the largest amplitude of s(t) at the end of the data symbol periods.

> 2 The requirements addressed by sub-clause 6.7.6 focus on the quality of the up-link signal on Interface ‘CAL’ due to distortions of the ideal signal by the signal processing within the LOOMO, e.g. filtering.

<!-- end of page 46 -->

**Table 6-5: Specification of Mask Shown in Figure 6-16**

|**Parameter**|**Value**<br>**Condition**|
|---|---|
|g<br>N<br>i<br>a1i<br>a2i<br>g<br>a<br>N<br>1<br>1|< 270 ns<br>a1i<br>i<br>NCF<br>= 0.5 and<br>a1i<br>i<br>NCF<br>= 0.5<br>for i<br>{1, 2, 3,<br>, Ng} where<br>a1i<sup>and</sup><br>a2i<br>are obtained by linear interpolation bet-<br>ween adjacent samples of<br>NCFi(n·<br>)<br>.|
|g<br>N<br>i<br>d<br>b<br>i<br>n<br>g<br>/<br>T<br>n<br>NCF<br>max<br>N<br>1<br>2<br>1<br>and<br>g<br>N<br>i<br>b<br>d<br>i<br>n<br>g<br>n<br>/2<br>T<br>NCF<br>max<br>N<br>1<br>1|< 12%<br>b<br>> 250 ns, provided that the index n of<br>the samples of<br>NCFi(n·<br>)<br>are rear-<br>ranged such that the<br>n<br>NCF<br>max<br>i<br>n<br>appears at n = 0, i.e. n·<br>=<br>= 0.|
|100<br><br>Magnitude of NCF( )||
|90 %<br>%||
|80 %<br>||
|70 %<br>||
|60 %<br> <br>40 %<br>**50 %**|**a**|
|30 %<br>||
|20 %<br> <br>||
|**12 %**||
|0 %<br>||
|-400<br>-300<br>-200<br>-10<br> <br> <br>**- b**<br>**a1**<br>-Td/ 2|0<br>0<br>100<br>200<br>300<br>400<br>Delay  rel. to peek<br>of NCF<br>[ns]<br>**b**<br>**a2**<br>Td/ 2|

**Figure 6-16: Mask for the Normalised Correlation Function NCF( )**

<!-- end of page 47 -->

### **6.7.7 Spectrum Mask**

The spectrum mask defines the limit lines for the power of the spectral components of the Euroloop up-link signal at the Interface „CAL‟. These limit lines are relative to the power of the maximum spectral component of the Euroloop up-link signal, i.e. 0 dB corresponds to the maximum spectrum component of the Euroloop up-link signal.

The limits lines of the spectrum mask of the Euroloop up-link signal shall not exceed the values given in Figure 6-17. These limits apply for a measurement bandwidth of 10 kHz using a RMS detector.

<!-- Start of picture text -->
10<br>11.1MHz 16.0MHz<br>0dBc 0dBc<br>0<br>10<br>7.3MHz 23MHz<br>20 -23dBc -23dBc<br>1.0MHz<br>30 -37dBc 30MHz<br>-35dBc 1000MHz<br>-40dBc<br>40<br>1 10 100 1 10 3<br>Frequency [MHz]<br>Relative Magnitude [dB]<br><!-- End of picture text -->

**Figure 6-17: Spectrum Mask of Euroloop Up-link Signal**

### **6.7.8 Impedance and Return Loss**

The Interface „CAL‟ shall comply with the specifications detailed in Table 6-6.

**Table 6-6: General „CAL‟ Interface Specifications**

|**Parameters**|**Specifications**|**Conditions**|
|---|---|---|
|Return Loss into<br>|8 dB|27.095 MHz<br>5 kHz|
|LOOMO||At nominal impedance at Interface „CAL‟ into<br>LOOMO|
|||Nominal impedance 50|

<!-- end of page 48 -->

## **6.8 Air Gap Interface**

### **6.8.1 Overview**

The air gap Interfaces „AL4‟ and „AL1‟ are located between the ELC and the Antenna Unit (AU) function of the On-board Equipment.

Interface „AL4‟ is used for the transmission of the activation signal from the On-board to the Trackside Equipment.

Interface „AL1‟ is used for the transmission of the up-link Euroloop signal from the Trackside to the On-board Equipment. Figure 6-18 shows the two Euroloop air gap interfaces.

<!-- Start of picture text -->
Loop Modem<br>(LOOMO)<br>Function Antenna Unit (AU)<br>Function<br>Jumper Cable Activation Signal<br>Termination<br>Euroloop Signal Interface  'AL4' Interface  'AL1'<br>Euroloop Leaky Cable (ELC) Function<br><!-- End of picture text -->

**Figure 6-18: Air Gap Interfaces „AL4‟ and „AL1‟**

### **6.8.2 Interface „AL4‟ – Euroloop Activation**

### **6.8.2.1 General Requirements**

The properties of the activation signal on Interface „AL4‟ shall comply with the requirements specified in SUBSET-036 [N6] for the „A4‟ Interface . This activation signal shall be picked up by the ELC. The nominal installation position of the ELC in the inner or outer foot of the rail is specified in sub-clause 6.10.7.

### **6.8.2.2 Maximum Magnetic Flux of Activation Signal**

For the magnitude of the maximum magnetic flux

Lmax<sup>, the limit3 of</sup>

### **Lmax**<sup>**= 250 nVs**</sup>

applies within the frequency range 27.095 MHz 5 kHz at the nominal installation position of the Euroloop Leaky Cable specified in sub-clause 6.10.7 using the Reduced Size Reference Loop (RSRL) specified in sub-clause 6.12.3.2.

> 3 More than one (1) On-board Antenna can be actively transmitting the activation signal within the same Loop Section.

<!-- end of page 49 -->

### **6.8.2.3 Activation and Deactivation of LOOMO by Activation Signal**

The LOOMO shall be activated by the presence of the activation signal on Interface „AL4‟. This activation signal shall comply with the requirements stated in the FFFIS for Eurobalise [N6] in regards to centre frequency and signal strength.

The activation time is important for the trackside installation rules detailed in sub-clause 6.10.

Provided that the activation signal on Interface „AL4‟ is used to activate the LOOMO,

1. the LOOMO shall start transmitting the Euroloop telegram into the air gap (Interface „AL1‟) upon the presence of the magnetic flux of the activation signal whose magnitude TE<sup>com-</sup> plies with

<!-- Start of picture text -->
L<br>TE<br>M<br><!-- End of picture text -->

<!-- Start of picture text -->
Lmax<br>20<br>M M 0  10<br><!-- End of picture text -->

Where **L** The magnetic flux **L**<sup>is specified in sub-clause 7.3.3.</sup>

- **L max** The maximum cable length in meter The cable specific attenuation in dB/m at 27 MHz

- **M 0** M 0<sup>= 0.25 is the calibration constant for cable length zero that accounts for</sup> the difference between the Euroloop Reference Tool (ERT) specified in subclause 6.12.3.3 and the real Euroloop trackside environment

The attenuation of the signal due to the type and length of the cable shall be taken into account by the LOOMO. The corresponding measurement procedure is specified in SUBSET103 [N5].

2. the LOOMO shall start transmitting the Euroloop telegram into the air gap (Interface „AL1‟) within the time frame tStart

   - **tStart 105 ms**

provided that the activation signal is present as specified in point 1 above.

3. the LOOMO shall remain activated for the time ton with

### **60 s < ton 90 s.**

Then the LOOMO shall become deactivated<sup>4</sup> .

Figure 6-19 shows the flow diagram for the activation of the LOOMO by the activation signal from Interface „AL4‟.

> 4 To sense the presence of the activation signal, the LOOMO may be deactivated to prevent the masking of the activation signal by spurious and harmonics of the Euroloop signal.

<!-- end of page 50 -->

<!-- Start of picture text -->
  Magnetic<br>No<br> Flux at Nominal Installation Position of ELC<br>TE L /<br>Yes<br>Start Transmitting Euroloop Telegram Into Air Gap Interface<br>'AL1' within<br>tStart  105 ms<br>Deactivate LOOMO After Time ton Elapsed With<br>60 s < ton  90 s<br><!-- End of picture text -->

**Figure 6-19: Flow Diagram for Activation of LOOMO by Activation Signal from Interface „AL4‟**

<!-- end of page 51 -->

### **6.8.3 Interface „AL1‟ - Up-link Data Transmission**

### **6.8.3.1 Electric Field in the Air Gap**

No requirements on the electric field generated by the signal radiated from the installed Euroloop Leaky Cable shall be met except the EMC ones defined in sub-clause 6.13.

### **6.8.3.2 Magnetic Field Strength in the Air Gap**

### **6.8.3.2.1 Magnetic Field Strength Limits**

With reference to Figure 6-20, the magnitude Hz of the z-component Hz (see Figure 5-3) of the magnetic field strength H of the wanted Euroloop Up-link signal at the reference position in the air gap (see sub-clause 5.5) without train

shall remain between 32 dB A/m and 67 dB A/m for 1. 90% of type M Loop section,

2. 98% of type S Loop section **at** approval of each installation.

- shall remain between 26 dB A/m and 73 dB A/m for

3. 90% of type M Loop section, 4. 98% of type S Loop section **after** approval of each installation.

The indicated magnetic field strength limits shall be measured within a 3 dB resolution bandwidth of 4.5 MHz centred at the centre frequency fc of the Euroloop signal (see sub-clause 6.7.5). All limits are RMS levels.

### **6.8.3.2.2 Magnetic Field Strength Margins**

The magnetic field strength along the track is affected e.g. by

- trackside debris,

- positions of the AU relative to the reference position (see sub-clause 5.5.2),

- weather conditions such as temperature or humidity,

- ageing, e.g. the laying of the ELC within the foot of the rail, and

- tolerances of system components.

To account for realistic combinations of the above mentioned influences a margin of

### **6 dB for trackside influences**

is accounted for in the magnetic field strength limits after approval of installation as mentioned above.

The resulting magnetic field strengths limits are illustrated in Figure 6-20.

<!-- end of page 52 -->

<!-- Start of picture text -->
Magnitude of z-Component of<br>Magnetic Field Strength<br>73 dBμA/m After  approval of installation<br>6 dB  (Margin for trackside influences  after<br>approval of installation class, i.e. laying of ELC)<br>67 dBμA/m At  approval of installation<br>The magnitude of the magnetic The magnitude of the mag-<br>field strength Hz shall remain netic field strength Hz shall<br>within the indicated range of 47 remain within the indicated<br>dB for range of 35 dB for<br>   - 90% of Loop sections of    - 90% of Loop sections of<br>     type M, and      type M, and<br>   - 98% of Loop sections of    - 98% of Loop sections of<br>     type S      type S<br>after  approval of installation. at  approval of installation.<br>32 dBμA/m At  approval of installation<br>6 dB  (Margin for trackside influences  after<br>approval of installation class, i.e. debris)<br>26 dBμA/m After  approval of installation<br><!-- End of picture text -->

**Figure 6-20: Limits of Magnitude of z-Component Hz of Magnetic Field Strength H with Margins for Trackside Installations**

### **6.8.3.3 Emission into the Environment**

The emissions of the Trackside Equipment to the environment is detailed in sub-clause 6.13.2.

<!-- end of page 53 -->

## **6.9 Environmental Conditions**

### **6.9.1 General Conditions**

The Trackside Equipment should fulfil the applicable requirements of EN 50125-3 [N25].

### **6.9.2 Sealing, Dust and Moisture**

The ELC should provide the IP67 environmental rating as defined in EN 60529 [N4]. The environmental rating for the LOOMO should be defined by the manufacturer. As a minimum, the LOOMO shall comply with IP20.

### **6.9.3 Debris (Informative)**

The debris layers accounted for within the margins of the magnetic field strength are e.g., water, snow, ice, ballast, sand, mud, iron ore, iron dust, coal dust, oil, and grease. Justification for the margins stated in sub-clause 6.8.3.2.2 and 7.3.2 are provided in Annex C.

<!-- end of page 54 -->

## **6.10 Trackside Installation Rules**

### **6.10.1 Maximum Length of Loop Sections**

The installation rules shall be defined by the manufacturer and should be in accordance with rules of the trackside infrastructure operator. General installation rules are provided in Annex D.

It shall be possible to operate a Loop section<sup>5</sup> of a length of up to 1000 m.

### **6.10.2 Minimum Length of Loop Section**

The minimum length of the Loop section shall allow for the transmission of at least three (3) times ND data symbols for trains with velocities up to the train speed vT stated in sub-clause 5.3.1. ND = 1100 data symbols which accounts for 1023 data symbols of a long Euroloop telegram plus at least 77 extra telegram data symbols as required for the decoding of the Euroloop telegram (see sub-clause on “coding requirements” in SUBSET-36). See sub-clause 5.4.4.2 for the corresponding availability of the ELS.

### **6.10.3 Distance between EOLM and Loop Section**

The distance between the EOLM and the Loop section should be such that trains running at train speed vT (see sub-clause 5.3.1) activate the On-board Equipment before reaching the Loop section.

For Loop sections which are not optimised for minimum length the distance can be shorter. It is also allowed to place an EOLM within a Loop section.

### **6.10.4 Minimum Distance between Loop Sections with Same Q_SSCODE**

To prevent reliability cross talk in parallel Euroloop arrangements, Euroloops with the same assigned SSCode but different assigned Loop messages and different Loop Identity Numbers (NID_LOOP) shall be installed with a minimum distance between the closest points of their Trackside Equipments of at least 50 m in horizontal and vertical direction to adjacent tracks and at least 300 m along the track.

### **6.10.5 Signal-to-Interference Ratio**

It shall be possible that Euroloops are activated simultaneously, and transmission of respective Loop messages is performed simultaneously without creating reliability cross-talk.

The Signal-to-Interference Ratio (SIR) denotes the ratio between the magnitude of the z- component of the magnetic field strength of the wanted Euroloop signal Hzw_Euroloop to the sum of the corresponding magnetic field strengths Hzu_Euroloop of the unwanted Euroloop signals with different SSCode along the Loop section.

The Signal-to-Interference Ratio (SIR) shall be better thanthe negative value of the Co-channel Rejection for Wideband (CRWB) **ACRWB** detailed in sub-clause 7.5.2.4.3, i.e.

SIR - **ACRWB.**

The SIR shall be met for Euroloop arrangements in parallel tracks. Where double Euroloops are installed this will not be possible in all cases. Where it is not possible a degraded system reaction time can occur in certain situations at stopping locations. Trackside engineering solutions have to

> 5 see sub-clause 4.3 for a definition of the Loop section.

<!-- end of page 55 -->

be defined if this is not acceptable, e.g. deactivation of loop at red signal, attenuation of stronger loop etc..

### **6.10.6 Euroloop Leaky Cable Requirements**

The properties of the Euroloop Leaky Cable (ELC) installed in the inner or outer foot of the rail according to the specifications given in sub-clause 6.10.7 shall allow the fulfilment of the air gap requirement stated in sub-clause 6.8.2 for Interface „AL4‟ and 6.8.3.2 for Interface „AL1‟.

In addition to the above requirement, any type of passive leaky coaxial cable can be used provided that the requirements stated in Table 6-7, Table 6-8 and Table 6-9 are met.

The cable should be of coupled mode type exhibiting no significantly dominant launch angle radiation / reception in radial direction.

**Table 6-7: General Requirements for Leaky Cable itself.**

|**Parameter**|**Value**|**Condition**|
|---|---|---|
|Power Return loss RL<br>_df_<br>_S_<br>_f_<br>_f_<br>_RL_<br>_f_<br>_f_<br>2<br>1<br>2<br>11<br>1<br>2<br>1<br>log<br>10|16 dB|9 MHz to 27.1 MHz<br>at nominal impedance<br>of leaky cable<br>with nominal imped-<br>ance termination|
|Nominal impedance|Zcable= 50<br>,<br>constant along cable|9 MHz to 27.1 MHz|
|Surface transfer impedance accord-<br>ing to IEC 62153-4-3 [N28]<br>(informative)|0.5 m<br>/m to 2.0 m<br>/m|at 13.5 MHz|
|Diameter of outer conductor|11 mm to 33 mm||
|Max. distance amaxof centre of leaky<br>cable from nominal installation posi-<br>tion|see sub-clause 6.10.7||
|Min. distance aminof outer conductor<br>of leaky cable from inner or outer foot<br>of rail|1.5 mm||
|Environmental conditions|According to sub-clause 6.9.||

**Table 6-8: Requirements for Termination.**

|**Parameter**|**Value**|**Condition**|
|---|---|---|
|Power return loss RL|16 dB|9 MHz to 27.1 MHz|
|_df_<br>_S_<br>_f_<br>_f_<br>_RL_<br>_f_<br>_f_<br>2<br>1<br>2<br>11<br>1<br>2<br>1<br>log<br>10||at nominal impedance<br>of leakycable|
|Nominal impedance|Z = 50|9 MHz to 27.1 MHz|
|Environmental conditions|According to sub-clause 6.9.||

<!-- end of page 56 -->

**Table 6-9: Requirements for optional Common Mode Chokes.**

|**Parameter**|**Value**|**Condition**|
|---|---|---|
|Power return loss RL|15 dB|9 MHz to 27.1 MHz|
|_df_<br>_S_<br>_f_<br>_f_<br>_RL_<br>_f_<br>_f_<br>2<br>1<br>2<br>11<br>1<br>2<br>1<br>log<br>10||with nominal imped-<br>ance termination|
|Nominal impedance|Z = 50|9 MHz to 27.1 MHz|
|Environmental conditions|According to sub-clause 6.9.||

Following parameters depend on the specific application and should be specified by the supplier, in order to meet the magnetic field strength limits for the according loop section as defined in subclause 6.8.3.2.1:

- coupling loss<sup>6</sup> ,

- longitudinal attenuation (cable loss),

- diameter over jacket.

> 6 The magnetic field strength in the air gap depends not only on the coupling loss of the cable but also on the output power of the LOOMO, the distance amin and the type of sleeper.

<!-- end of page 57 -->

### **6.10.7 Installation of Euroloop Leaky Cable**

The Euroloop Leaky Cable (ELC) shall be clamped to the inner or outer foot of the rail within distance intervals of maximum 3 m.

Figure 6-21 defines the nominal installation position of the ELC. The cable shall typically stay within the lateral limit of the foot of the rail. Deviations from this nominal installation position of the ELC are allowed for e.g.

- elongation and contraction of the ELC caused by climatic variations,

- mounting tolerances of the ELC, and

- by-passing rail side obstacles such as axle counters, isolation joints, guide rails, points, and crossings.

The maximum deviation of the ELC from its nominal installation position in the inner or outer foot of the rail shall be

### **amax < 140 mm.**

The ELC shall not be allowed to enter the railway loading gauge. Additionally, the ELC shall not enter the zone specified by the distances

### **C1 = ½ · H, and C2 = 100 mm**

from the Top of Rail (see Figure 6-21), where D = 0.5 m from the middle of the track, and H denotes the height of the rail.

<!-- Start of picture text -->
Top of Rail<br>C1 D C2 D H<br>Top of Sleeper<br>Sleeper<br><!-- End of picture text -->

**Figure 6-21: Nominal Installation Position of ELC with Indication of Possible Attachment Method to the inner and outer Foot of the Rail**

The supplier should define installation rules which cover at least following parameters:

- type of cable,

- position of cable (inner or outer foot of the rail),

- type of rail profile (e.g. UIC 60),

- type of sleeper (concrete, wooden, steel),

- type of clamps and distance between clamps,

- max. distance cable – rail,

- the standardised ELC Reference Tool (ERT) defined in sub-clause 6.12.3.3 considers the worst case situations with respect to all points above, and

- arrangements for track “distortions” as rail joints, points, metal objects (e.g. guard rails).

<!-- end of page 58 -->

Within a loop section it shall be allowed to change from the inner to the outer foot of the rail and/or to change from one rail to the other within the same track. For such situation the supplier should define an additional installation rule which covers at least following parameter:

type of crossing cable (e.g. standard coaxial jumper cable)<sup>7</sup> .

A jumper cable should leave the rail in an almost right angle to reduce field strength peaks.

In case of double Euroloop arrangements the cable segments should both be placed in the inner foot or both in the outer foot of the two rails. Using different positions to balance the field strength is not allowed.

### **6.10.8 Assignment of Spreading Code**

The SSCode assigned to the transmission of each Euroloop Trackside Equipment shall be identical to the one transmitted by the corresponding EOLM to the On-board Equipment.

### **6.10.9 Quality of Installation**

### **6.10.9.1 Magnetic Field Strength of Euroloop Signal**

The trackside installation shall provide the Quality of Installation (QoI) detailed below for subsection of Type M and S (see sub-clause 6.1.2).

1. The QoI for moving trains (QoIM) is defined by the total length of the range of x-positions at the reference position (see sub-clause 5.5.2) along the track within a Loop section, where

   - the magnitude Hzw of the z-component Hzw of the magnetic field strength Hw of the wanted Euroloop signal remains within the limits stated in sub-clause 6.8.3.2, divided by the length of this Loop section. The QoIM shall be 90% minimum. the magnitude Hzu of the z-component Hzu of the magnetic field strength Hu of the sum of the un-wanted Euroloop signals remains within the limits given by Hzw recorded under point 1 above plus the limit for the Signal-to-Interference Ratio (SIR) as stated in subclause 6.10.5, divided by the length of this Loop section. The QoIM shall be 90% minimum.

2. The QoI for trains at standstill (QoIS, associated to Type S sub-sections only) is defined by the probability, that

- the magnitude Hzw of the z-component Hzw of the magnetic field strength Hw of the wanted Euroloop signal remains within the limits stated in sub-clause 6.8.3.2 at any reference position (see sub-clause 5.5.2) within the sub-section. The QoIS shall be 98% minimum.

- the magnitude Hzu of the z-component Hzu of the magnetic field strength Hu of the sum of the un-wanted Euroloop signals remains within the limits given by Hzw recorded under point 2 above plus the limit for the Signal-to-Interference Ratio (SIR) as stated in subclause 6.10.5, divided by the length of this Loop section. The QoIS shall be 98% minimum.

> 7 If a leaky cable is used for crossings a magnetic field strength at the reference position might be generated which violates the limits stated in sub-clause 6.8.3.2.1 and therefore might contribute to a reduction of the QoI as specified in subclause 6.10.9.

<!-- end of page 59 -->

<!-- Start of picture text -->
Magnitude of z-Component of Magnetic Field Strength<br>67 dBµA/m<br>Type M Section: 90%<br>within indicated range  at<br>approval of installation<br>Type S Section: 98%<br>32 dBµA/m<br>Distance<br>Length of Loop section (100%)<br><!-- End of picture text -->

**Figure 6-22: Limits on the Magnitude of z-Component of Magnetic Field Strength in the Air Gap at the**

**Reference Position for Loop Sections of Type M and S**

## **6.11 Specific Electrical Requirements**

### **6.11.1 General**

During normal operation, as well as in accidental conditions, the installation of the Trackside Equipment and the related controlling interface cables shall be provided with suitable means to ensure:

- protection of persons against electric shock hazard (e.g., stepping over the ELC of the LOOMO);

- protection of equipment against damage due to over-voltage.

### **6.11.2 Protective Provisions Relating to Electrical Safety and Earthing**

Applicable parts of EN 50122-1 [N23] shall apply.

### **6.11.3 Insulation Co-Ordination**

For the insulation co-ordination EN 50124-1 [N19] applies.

### **6.11.4 Dielectric Tests**

Dielectric tests shall be carried out on specimen of typical arrangements of LOOMO with the LOOMO controlling interface cable, in order to verify the fulfilment of the insulation requirements of sub-clause 6.11.3 above. Tests shall be organised and carried out in accordance with Annex B of EN 50124-1 [N19].

<!-- end of page 60 -->

## **6.12 Test Requirements**

### **6.12.1 General**

This sub-clause lists the test tools required to test the Trackside Equipment. The specifications of these test tools are provided in the SUBSET-103 entitled “Test Specification for Euroloop” [N5].

### **6.12.2 Test Signals**

The Test Signals for the On-board Equipment are defined in SUBSET-103 [N5].

### **6.12.3 Test Tools**

### **6.12.3.1 Magnetic Field Probe**

For the measurement of magnetic field strengths, the Magnetic Field Probe (MFP) shall be standardised.

The MFP shall comply with the requirements stated in Table 6-10 below.

**Table 6-10: Specifications of Magnetic Field Probe**

|**Parameter**|**Value**|**Condition**|
|---|---|---|
|Type of Antenna|Magnetic Field Antenna (Loop Antenna)||
|Loop Area AMFP|AMFP= 0.0195 m<sup>2</sup><br>5%||
|Height / Length Ratio of Loop|1.115<br>5 %|Rectangular|
|Cross-Polarisation Isolation (Min.)|> 10 dB|5 MHz to 30 MHz|
|Electric Field Rejection|> 20 dB|5 MHz to 30 MHz|

### **6.12.3.2 Reduced Size Reference Loop**

For the measurement of the magnetic flux of the activation signal on Interface „AL4‟ in the air gap, the Reduced Size Reference Loop (RSRL) in longitudinal position specified in SUBSET-036 shall be used [N6]. The longitudinal position is defined by the longest side of the RSRL parallel to

- the x-axis of the rail for measurements of the z-component of the magnetic flux,

the z-axis for measurements of the x- and y-component of the magnetic flux.

The area of this Loop shall be 200 mm 390 mm, see sub-clause 5.2.2.4 in SUBSET-036.

<!-- end of page 61 -->

### **6.12.3.3 ELC Reference Tool**

The ELC Reference Tool (ERT) is a model of the track with ELC at its nominal installation position (see sub-clause 6.10.7). The ERT shall be used as receiving antenna to test the activation of the LOOMO by the activation signal from Interface „AL4‟. The activation signal requirements are specified in sub-clause 6.8.2.

This tool

1. shall be a model of the real environment,

2. shall be no longer than 6 m to be suitable for laboratory environment,

3. shall include a return path for the signal currents,

4. shall model the influence of sleepers,

5. shall include a model for the rails, and

6. shall include a model of the Euroloop Leaky Cable (ELC) in the foot of the model of the rails.

7. shall allow the rotation of the ELC around its longitudinal axis.

The ERT shall be standardised.

### **6.12.4 Test Mode**

LOOMO‟s operated in “test mode” transmit the un-modulated Euroloop signal of centre frequency fc as specified in sub-clause 6.7.5 irrespective of the state of the activation / deactivation of the LOOMO detailed in sub-clause 6.2.4. This mode of operation shall only be used for testing purposes.

<!-- end of page 62 -->

## **6.13 EMC Requirements**

### **6.13.1 Emission – Excluding Aspects Related to the Air Gap**

The applicable EMC standard for Trackside Equipment (TE) is EN 50121-4 [N3].

The Trackside Equipment shall comply with the emission requirements stated in Table 6-11.

**Table 6-11: Emission Requirements for Trackside Equipment**

|**Topic**|**Standard**|**Reference**|
|---|---|---|
|Enclosure|EN 50121-4 [N3]|Clause 5|
|AC or DC terminals,<br>Signal lines|EN 50121-4 [N3]|Clause 5|

### **6.13.2 Emission – Aspects Related to the Air Gap**

The magnetic field-strength at 10m from the ELC shall comply with EN 302 609 [N26].

The out-band emission limits from the ELC shall comply with the EN 302 609 [N26].

Measurements to prove compliance with EN 302 609 [N26] are required only for type approval of equipment and ELC installation type.

### **6.13.3 Immunity**

Immunity requirements for Trackside Equipment (TE) are specified in EN 50121-4 [N3].

The Trackside Equipment shall comply with the immunity requirements stated in Table 6-12.

**Table 6-12: Immunity Requirements for Trackside Equipment**

|**Topic**|**Standard**|**Reference**|
|---|---|---|
|Enclosure|EN 50121-4 [N3]|Table 1|
|Input and Output|EN 50121-4 [N3]|Table 2|
|DC Power Ports|EN 50121-4 [N3]|Table 3|
|AC Power Ports|EN 50121-4 [N3]|Table 4|
|Ground Connection|EN 50121-4 [N3]|Table 5|

The requirements do neither apply for the in-band frequency range defined in sub-clause 6.13.2, nor for the frequency range ±500 kHz centred on the nominal frequency of 27.095 MHz of the activation signal.

<!-- end of page 63 -->
