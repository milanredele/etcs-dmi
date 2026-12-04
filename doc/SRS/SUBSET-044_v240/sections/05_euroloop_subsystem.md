# **5 EUROLOOP SUBSYSTEM**

## **5.1 Architectural Layout**

### **5.1.1 Euroloop within ERTMS/ETCS**

The SUBSET-026-2 [N7] provides the basic description of the system proposed to satisfy the mandatory functional requirements of the overall Functional Requirements Specification (FRS) of ETCS.

In ETCS Level 0, line side optical signals or other means of signalling external to ERTMS/ETCS are used to give movement authorities to the driver. ETCS Level 0 uses no track to train transmission except (unlinked) Eurobalises to announce/command ETCS level transitions. Therefore, Eurobalises still have to be read.

In ETCS Level 1, the train control information is transmitted to the train using either a controlled or a fixed Eurobalise. In-fill information may be provided by the Eurobalise system, by the Euroloop, or by the radio in-fill system (see Figure 5-1).

<!-- Start of picture text -->
Radio in-fill<br>optional<br>Interlocking<br>ETCS<br>LEU<br>Euroloop Eurobalise End of track<br>segment<br><!-- End of picture text -->

**Figure 5-1: ERTMS/ETCS Level 1 with In-fill**

The Euroloop Subsystem (ELS) provides signalling in-fill information in advance as regard to the next main signal in the train running direction as soon as they become available. This improves the availability of ETCS Level 1 train systems as it allows train operation without release speed. SUBSET-026-3 specifies the corresponding System Requirements Specifications (SRS) of the ELS.

Depending of the ETCS level, the trackside sub-system can be composed of

- Eurobalise,

- Lineside Electronic Unit (LEU),

- the radio communication network (GSM-R),

- the Radio Block Centre (RBC),

- Euroloop, and

- Radio in-fill unit.

<!-- end of page 16 -->

ETCS Level 1 track-to-train communication is provided by either or a combination of the Eurobalise, the Radio in-fill or the Euroloop system.

The Eurobalise system represents a spot transmission communication system to transmit trackside information to the On-board system.

The Euroloop Subsystem is a semi-continuous, intermittent transmission system. It transmits in-fill information from the trackside infrastructure to a train (up-link) at standstill or movement along a section of the track (see also [N7], and [N8]. It uses a leaky cable as a trackside transmission antenna. The Euroloop system is composed of an On-board Equipment and one or several Trackside Equipments.

### **5.1.2 Interfaces Overview**

Figure 5-2 identifies all interfaces of the ELS.

<!-- Start of picture text -->
ERTMS / ETCS Kernel<br>Kernel  Interface<br>On-board Equipment (OE)<br>LTM Function<br>BTM 'VL'  Interface<br>Function Loop Decoder Loop Receiver<br>(LD) Function (LR) Function<br>Antenna Unit (AU) Function<br>'AL4'  Interface 'AL1'  Interface<br>Air Gap<br>(Activation Signal) (Uplink)<br>Euroloop Leaky Cable (ELC) Function<br>'CAL'  Interface Termination<br>Balise<br>'CL2'  Interface<br>Function<br>Loop Modem (LOOMO) Function 'CL3'  Interface<br>'CL6'  Interface<br>Transmission Line Trackside<br>LEU     LOOMO Equipment (TE)<br>'CL1'  Interface Euroloop Subsystem (ELS)<br>Lineside Electronic Unit<br>(LEU)<br>Data Interface  'S'<br>to Interlocking<br><!-- End of picture text -->

<!-- end of page 17 -->

**Figure 5-2: ELS Interfaces**

It is desired but not mandatory to use the same Antenna Unit (AU) function for the Euroloop and Eurobalise functionality.

|**Interface 'CL1'**|This interface is used to transmit Euroloop telegrams from the LEU to the<br>LOOMO. It is located at the output of the LEU.|
|---|---|
|**Interface „CL2‟**|This is an optional interface that shall indicate the status of the LOOMO.|
|**Interface „CL3‟**|This interface may be used to activate the LOOMO by an external activation<br>signal.|
|**Interface „CL6‟**|This interface is used to power the LOOMO from an external power source.|
|**Interface 'CAL'**|This interface is the trackside interface at the output of the LOOMO. It is used to<br>verify the Euroloop signal‟s compliance with the corresponding requirements in<br>this document at the output of the LOOMO.|
|**Interface „AL1‟**|This interface is used for transmitting up-link Euroloop telegrams from the Eu-<br>roloop Leaky Cable (ELC) to the Antenna Unit function. Telegrams shall be sent<br>to the air gap with the same data rate as they are received from Interface 'CL1'.|
|**Interface „AL4‟**|This is the interface used to activate the LOOMO. The signal on this interface is<br>subsequently called “activation signal”. It is radiated by the Antenna Unit (AU)<br>function into the air gap. The Eurobalise system uses this signal to tele-power<br>Eurobalises (see [N6]).|
|**Interface „VL‟**|This interface is used to test and verify the On-board functionality. A company<br>specific adapter may provide the specified interface.|
|**Kernel Interface**|This company specific On-board interface links the LTM Function with the<br>ERTMS / ETCS Kernel.|

<!-- end of page 18 -->

## **5.2 Functional Requirements**

### **5.2.1 Extension of Eurobalise Functions**

The ELS is a straightforward extension of the Eurobalise subsystem [N6]. While Eurobalise represents a spot transmission system, Euroloop performs the function of a semi-continuous transmission system allowing transmission of information from a section of the track to the train. A main and basic task for ELS is to transmit in-fill information according to [N8].

Location references for a train are provided by End of Loop Markers (EOLMs). It is not allowed to deduce any position information or any location reference from an ELS or from an Euroloop signal.

### **5.2.2 Identification and Activation of Trackside Equipment**

### **5.2.2.1 Identification**

Eurobalise functions do not depend on ELS but the ELS functions need some Eurobalise functionality as a prerequisite for the purposes detailed below.

Eurobalise functionality is required for all functions needed to transfer the EOLM packet from the trackside installation to the On-board function. The packets, variables, and qualifiers transmitted by the EOLM from the Trackside installation to the On-board Equipment attributed to a particular Euroloop are defined in SUBSET-026-7 [N9].

### **5.2.2.2 Transfer of Spreading Code Number to Loop Receiver**

After transfer of the received SSCode Number (the Q_SSCODE) by the ERTMS / ETCS Kernel to the LTM Function Unit of the On-board Equipment, the Loop Receiver (LR) shall be enabled to receive Loop messages matching the spread spectrum signal with the particular SSCode of the addressed Euroloop.

### **5.2.2.3 Modes of Operation**

LOOMO‟s modes of operation and the switching among them are specified in sub-clause 6.2.3 and 6.2.4.

### **5.2.3 Coupling and Modulation**

The transmission of data between the Trackside Equipment and the On-board Equipment of the ELS shall be performed by using a combination of the two following methods:

- **Magnetic coupling** in the air gap. The ELS shall generate a magnetic RF field that shall be picked up by the Antenna Unit function. The magnetic field shall be generated by an RF signal injected into an Euroloop Leaky Cable. The z-component of this field shall induce a voltage in a receiving loop antenna contained in the Antenna Unit function (see Figure 5-3 for definition of geometrical references).

- **Direct Sequence Spread Spectrum (DSSS) modulation** (see Annex B) of the RF carrier signal. Use of different Spread Spectrum Codes (SSCodes) for different Trackside Equipment shall allow selective reception of the transmitted data by an On-board Equipment. Individual transmission channels are identified by their SSCode Numbers (Q_SSCODE) and are therefore individually accessible (so-called Code Division Multiple Access (CDMA)). One of the 15 SSCodes with Q_SSCODE Number 0 through 14 of length Nc = 472 according to Table F- 1 of Annex F shall be assigned to each Euroloop Trackside Equipment. The additional SSCode with Q_SSCODE fifteen (15) shall be used _exclusively_ for testing purposes and it shall not be transmitted by the EOLM to the ERTMS/ETCS Kernel.

<!-- end of page 19 -->

### **5.2.4 Multiple Trackside Equipment or On-board Equipment in Operation**

A single Antenna Unit function may activate more than one Trackside Equipment at the same time. The use of CDMA allows for discrimination between superimposing Euroloop signals originating from adjacent tracks.

More than one Antenna Unit function can be positioned within the Loop section. This may happen if more than one train is positioned within this section or if more than one On-board Equipment is installed on a single train. This may lead to situations where more than one On-board Equipment may receive the same Loop message of a single Trackside Equipment at the same time.

### **5.2.5 Coding Requirements**

### **5.2.5.1 Telegram Coding**

The structure and the protection of the Euroloop telegrams generated by the LEU shall be the same as for Eurobalise telegrams as defined in the sub-clause entitled “Coding Requirements” of [N6], and the Eurobalise Coding Strategy shall apply.

### **5.2.5.2 Error Detection**

The error detection shall be according to the sub-clause entitled “Coding Requirements” in the SUBSET-036 [N6]

### **5.2.5.3 Transmission of Messages on Application Level**

The general format shall be according to the sub-clause entitled “Coding Requirements” in the SUBSET-036 [N6].

### **5.2.6 Reliable Data Transmission**

Sufficient protection of the data against thermal noise, interference and signal distortion in the air gap shall be achieved by data protection on a higher protocol level as defined in sub-clause 5.2.5.1.

Reliable prevention of insertion/cross talk (in case of a failure of the CDMA selection process) is provided on a higher system level (by the Kernel, see sub-clause 7.4) using the Loop Identification Number (NID_LOOP, see also SUBSET-026-7 [N9]).

### **5.2.7 Telegram Switching**

A telegram is repeated “forever”, i.e., for the whole duration of a train passage along a Loop section. If the transmitter, i.e. the LEU, switches to a new telegram, a string of all zeros or a string all ones shall be inserted between the last transmitted bit of the old telegram and the first transmitted bit of the new telegram (the “last" and “first" transmitted bit can be any bit in the telegram and need not be b0 and bn-1, respectively, see the sub-clause entitled “Telegram Switching” of SUBSET-036 [N6]).

The length of this inserted string shall be between 75 and 128 bits (see also [N6]).

<!-- end of page 20 -->

## **5.3 Performance Requirements**

### **5.3.1 Train Speed**

The ELS shall be able to transmit data between the Trackside and On-board Equipment for trains with speeds up to vT = 350 km/h.

### **5.3.2 System Response Times**

The system response times associated with transmission of Euroloop signal from the Trackside to the On-board Equipment allows to fulfil the Performance Requirements for Interoperability stated in SUBSET-041 [N16] taking into account the need on response times of further system parts of the ERTMS/ETCS (see also sub-clause 6.8.2.3, and 7.4.4).

<!-- end of page 21 -->

## **5.4 RAMS Requirements**

### **5.4.1 General**

The Reliability, Availability, Maintainability and Safety (RAMS) requirements constitute global characteristics of the long-term operation of the constituents involved in the Transmission System. They are achieved by the application of established engineering concepts, methods, tools, and techniques throughout the lifecycle of the system. The RAMS requirements are expressed in qualitative and quantitative terms that ensure both availability and safety.

A detailed RAMS Program shall be agreed for a given constituent under consideration, and shall be implemented throughout the lifecycle of that system. The RAMS Program (RAM Program and Safety Plan) shall address issues related to RAMS management, reliability, availability, maintainability, and safety, in accordance with the applicable definitions of EN 50126 [N20].

Annex B of EN 50126 [N20] gives guidelines, methods, and tools suggested for the preparation of a generic RAMS Program.

### **5.4.2 Top Level Functionality**

Table 5-1 lists the top level functionality of the constituents of the Euroloop Transmission System in terms of basic functions with the related top level hazards.

**Table 5-1: List of Relevant Top Level Functionality and its Related Top-Level Hazards**

|**No.**|**Function Description**|**Related Hazards**<br>(see also sub-<br>clause 5.4.6.2.2)|
|---|---|---|
|FL1|Transmit protected data from trackside devices to the intended<br>train devices|H4, H9|

### **5.4.3 Reliability**

### **5.4.3.1 General Requirements**

The reliability of the constituents of the Transmission System defines the probability to perform the basic functions defined in Table 5-1 in sub-clause 5.4.2 under given conditions for a given time interval.

For a given application case, the overall RAM Program and the related quantitative and qualitative targets shall be agreed. Its implementation shall cover the entire lifecycle of the system.

The reliability analyses shall consider the following issues:

- Functional analysis and failure definition for the system under consideration.

- Prediction of reliability.

- Fault Tree Analysis or Failure Modes Effects Analysis.

- Apportionment of reliability targets (MTTF) for the various components of the system.

- The overall RAM program.

- Reliability Assurance Plan for each hardware assembly.

- Quality Assurance Plan for software components.

- Reliability Test Plan.

<!-- end of page 22 -->

Collection of operational data for the assessment of the achieved reliability.

The MTTF (Mean Time To Failure) for a given constituent of the Transmission System might fluctuate with the time. The reliability targets concern the mean MTTF value over the operational lifetime. In general, the minimum operational lifetime shall be 20 years.

The ELS shall comply with the reliability requirements stated in EN 50126 [N20].

### **5.4.3.2 Reliability Cross Talk**

Reliability cross talk is defined as an interfering effect on the transmission of data such that transmission is corrupted but not interpretable as other valid information, or unattainable, due to e.g. a non-intended Euroloop transmitter.

The constituents of the Transmission System shall operate so as to ensure that reliability cross-talk from, and to, adjacent tracks does not adversely affect the overall reliability. The trackside installation rule provided in sub-clause 6.10.5 states the limit for the Signal-to-Interference Ratio (SIR) of wanted to unwanted Euroloop signals power on Loop sections of type M and S.

### **5.4.4 Availability**

### **5.4.4.1 General Requirements**

The availability of the constituents of the Transmission System defines the ability to perform the basic functions defined in Table 5-1 in sub-clause 5.4.2 under given conditions at a given instant in time, or over a given time interval, assuming that the required external resources are provided.

The availability analysis for the system shall consider:

- The intrinsic availability of the components.

- The functional redundancy of critical components.

- The distinctions of the possible failures according to the basic categories of immobilising failure, service failure, and minor failure (according to definitions of EN 50126 [N20]).

- The overall RAM Program.

- The way of collecting operational data for the assessment of the achieved availability.

The ELS shall comply with the availability requirements stated in EN 50126 [N20].

**Note:** The ELS is a radio based transmission system and therefore a missing transmission may be a normal operational case. Such a situation is admitted and reflected by the specified Quality of Installation (QoI) figures given in sub-clause 6.10.9.

<!-- end of page 23 -->

### **5.4.4.2 Impaired or Disabled Transmission**

The transmission might be temporarily impaired or disabled due to interference, cross-talk, propagation effects or defective equipment. In this case the reaction of the ERTMS/ETCS Kernel is the same as without installed Loop Transmission Module (LTM). Therefore, the ELS is only used for infill purposes as detailed in sub-clause 5.1.1 and specified in SUBSET-026-3 [N8].

The availability AELS of the Euroloop system decomposes into

- the availability ATE of the Trackside Equipment (TE),

- the availability AOE of the On-board Equipment (OE), and

- the availability ARC of the Radio Channel (RC).

As these three availabilities are statistically independent of each other, AELS amounts to

The availability of the radio channel for independent and identically distributed data symbol errors is given by

where N is the length of the Euroloop telegram (see sub-clause 6.3.3), and M denotes the number of available telegrams to the On-board Equipment.

Table 5-2 shows the availability ARC of the Euroloop radio channel as a function of the number M of available Euroloop telegrams along the Loop section provided the BER amounts to BER 2 10<sup>-4</sup> and N is 1100 (long Euroloop telegrams with1023 data symbols plus 77 extra data symbols as required for the decoding of the Euroloop telegram, see sub-clause on “coding requirements” in SUBSET-36 and sub-clause 6.3.3). This applies within the entire specified range of environmental conditions and train speeds.

**Table 5-2: Availability and Un-Availability of the Euroloop Radio Channel**

|**Number M of Available**<br>**Euroloop Telegrams**|**Availability of the Euroloop**<br>**Radio Channel ARC**|
|---|---|
|1|80.2%|
|2|96.0%|
|3|99.2%|
|4|99.84%|
|5|99.96%|

According to EN 50126 [N20] the availability ATE, and AOE of Trackside, and On-board Equipment, respectively, is

where MUTTE, and MUTOEis the Mean Up Time and MDTTE, and MDTOE the Mean Down Time of the Trackside, and On-board Equipment, respectively.

The MUT shall be defined by the manufacturer of the equipment.

<!-- end of page 24 -->

The MDT is dependent on the application (railway) and is therefore out of the scope of this specification.

### **5.4.5 Maintainability**

The maintainability of the constituents of the Transmission System defines the probability that an active maintenance action to any component of the system can be successfully carried out within a given time interval under defined conditions and procedures.

The ELS shall comply with the maintainability requirements stated in EN 50126 [N20].

### **5.4.6 Safety**

### **5.4.6.1 General**

The figures for the safety goals of the ETCS On-board and trackside constituents, and in particular of the Loop components are deduced from the safety-analysis of SUBSET-088-3, which is in accordance with the requirements of the EN 50126 [N20].

All work pertaining to safety shall comply with the standards SUBSET-088 [N12] and [N13], SUBSET-091 [N14], EN 50126 [N20], EN 50128 [N21], EN 50129 [N22], and EN 50159-1 [N27]).

The _physical loop channel_ is defined as the hard- and software part of the ELS, and is located between the output of the LEU (Interface „CL1‟) and the input of the Kernel Interface. The _trusted parts_ of this physical loop channel are defined in SUBSET-088-3 [N13] and SUBSET-091 [N14].

### **5.4.6.2 Safety Targets of the Euroloop Subsystem**

### **5.4.6.2.1 Overview**

The safety targets of the Euroloop are based on a safety analysis and can be deduced from the requirements of the ERTMS/ETCS SUBSET–091 [N14]. Derivations of the safety targets of the Euroloop are documented in ERTMS / ETCS SUBSET-088-3 [N13].

### **5.4.6.2.2 Transmission Hazards**

The potential transmission hazards are (see SUBSET-088-3 [N13])

|**Corruption**(TRANS-LOOP-1)**:**|Transmission of an erroneous telegram/telegrams interpret-<br>able as correct.|
|---|---|
|**Deletion:**|The missing of reception along a whole Loop Section.|
|**Insertion**(TRANS-LOOP-3)**:**|Erroneous reporting of a Loop in a different track, or at a dif-<br>ferent position along the same track, with reception of valid<br>telegram/telegrams, i.e.**cross talk**.|

Specifically, regarding the **corruption** hazard H4, it includes the concept of a non-trusted channel in accordance with EN 50159-1 [N27]. The boundaries of the non-trusted channel are supplier specific, and the following concepts apply:

- Each supplier has to define the boundaries between the non-trusted channel and the trusted part of the channel based on the definitions of all possible failures as defined in EN 50159-1 [N27].

<!-- end of page 25 -->

- Provided that the On-board part is equal to or better than the “Basic Receiver” defined in the sub-clause entitled “Basic Receiver Operation” of SUBSET-036 [N6], and performs all the consistency checks on the received data that are required by the System Requirements Specification (SRS, see UNISIG SUBSET-026), it can be assumed that the coding requirements, and the defined Basic Receiver (see SUBSET-036 [N6]), protects against all possible failures leading to corruption within the non-trusted channel (as defined by EN 50159-1 [N27]).

- The trusted part of the channel will need a demonstration that a minimum Tolerable Hazard Rate is fulfilled (see UNISIG SUBSET-088, Part 3, TRANS 1, [N13]).

For a formal approval of the non-trusted channel, a safety demonstration is required to the level of 10<sup>-11</sup> failures/hour considering the mission profile defined in higher-level system documentation (see UNISIG SUBSET-088, Part 3 [N13] and SUBSET-091 [N14]).

In case of the Loop, **deletion** is not considered as an issue since the Loop is supposed to provide an in-fill function which, under certain conditions, will release the On-board Equipment from a braking intervention (see also sub-clause 5.4.4.2). According to part 2 of SUBSET-088-1 [N12], the Loop is used to transmit data that are less restrictive, i.e. as specified in SUBSET-026-3 [N8]. Additionally, there are no safety requirements involved on potential downgrading a signal aspect. Therefore, deletion of a Loop messages will result in a failure to the safe side and is therefore not considered to be a hazard (see sub-clause 4.1.16 of Annex A of SUBSET-088-3 [N13]).

To get an Euroloop **insertion** event, first an Eurobalise message cross-talk must occur conveying EOLM information. Since this barrier by itself is strong enough to fulfil the safety targets, there are no additional requirements on Euroloop with respect to insertion/cross-talk. Thus insertion/cross talk with respect to the loop is not considered to be a hazard. See also sub-clause 5.4.6.3.1.4.

- NOTE: TRANS-LOOP-1 denotes the hazard associated with **corruption** . TRANS-LOOP-3 denotes the hazard associated with **insertion/cross talk** . The terms **“insertion”** and **“cross-talk”** are synonymously used.

### **5.4.6.2.3 Apportionment of ETCS Core Hazards to ELS Constituents**

**Table 5-3: Safety Hazards Associated with Corruption (TRANS-LOOP-1) with Indication of Target failures per hour [f/h]**

|**Safety**<br>**Hazards**|**Corruption**(TRANS-LOOP-1): Incorrect loop message re-<br>ceived by the On-board Kernel functions|**Target**<br>[f/h]|
|---|---|---|
||**On-board Function**||
|LTM-H4|Transmission of erroneous telegram/telegrams, interpretable<br>as correct, due to failure within the On-board LTM function.|< 10<sup>-11</sup>|
||**Trackside Function**||
|LO-H4|Transmission of erroneous telegram/telegrams interpretable<br>as correct, due to failure within a Loop.|< 10<sup>-11</sup>|

The related function is found in Table 5-1, and the origin of failure is amongst

Loop cable,

<!-- end of page 26 -->

- On-board Transmission Equipment,

- LEU,

- Air Gap,

- Interface „CL1‟, and

- Programming.

<!-- end of page 27 -->

### **5.4.6.3 Basic Principle of the Safety Concept**

### **5.4.6.3.1 Safety of Data Transmission**

### **5.4.6.3.1.1 General Requirements**

An ELS shall only be implemented as supplement to an Eurobalise Transmission System and an ERTMS/ETCS Kernel function (see sub-clause 5.2.2).

No single independent failure shall result in a hazard classified as „catastrophic‟ or „critical‟ in terms of hazard severity. The hazard severity levels are provided in EN 50126 [N20]. Secondary or dependent failures that occur as a result of an initial failure shall be considered in combination with that initial failure.

A safety case shall demonstrate the fulfilment of the safety targets as detailed in sub-clause 5.4.6.2 and 5.4.6.3.2.2.

### **5.4.6.3.1.2 Ensuring Integrity of Euroloop Telegrams**

Any design of the Trackside and On-board Equipment is acceptable provided that the safety targets are met. These safety targets require that there shall be no transmission of correctly coded telegrams from the Trackside to the On-board Equipment with wrong information content at any time instant. One possibility to avoid this is that the data transmission between Interface 'CL1' and the ERTMS/ETCS Kernel is fully bit transparent. In this case, it is not possible that a single symbol or multiple symbols are inserted, deleted or otherwise rearranged within the ETCS Telegrams on the whole ELS transmission path between the Interface 'CL1' and the output of the Loop Receiver function.

### **5.4.6.3.1.3 Impaired Transmission**

Impaired transmission means, that one or more data bits of an Euroloop telegram are corrupted. In this case, an Euroloop telegram shall not be detected as correct. The basic receiver operation of the Loop Decoder (LD) function shall ensure that only correct Euroloop telegrams are accepted and fed to the ERTMS/ETCS Kernel. This requirement is fulfilled by the coding of the Euroloop telegrams (see also sub-clause 7.2.2).

### **5.4.6.3.1.4 Insertion/Cross Talk**

The use of SSCode numbers (Q_SSCODE) and their associated SSCodes is not safety relevant for the Euroloop Transmission system since the loop identity is matched with the EOLM information by the ERTMS/ETCS Kernel.

**Safety cross talk** is defined as the acceptance of a 'valid' message by an unintended receiver, i.e., an erroneous reporting of a Loop telegram in a different track or possibly at another location of the same track (also called **insertion/cross talk** ). The Euroloop functionality shall ensure that safety cross talk from and to adjacent tracks and within the same track is not possible. This shall be included in the safety case.

The safety cross talk prevention is realised within the ERTMS/ETCS Kernel by comparing the Loop Identification Number (NID_LOOP, see SUBSET-026-7 [N9]) contained within the received loop message with the corresponding Loop Identification Number contained in the End of Loop Marker (EOLM) Packet that announced the Loop to the On-board Equipment (see also sub-clause 5.2.2). If this comparison reveals unequal Loop Identification Numbers, the ERTMS/ETCS Kernel rejects the corresponding Euroloop telegram.

<!-- end of page 28 -->

Reliable prevention of safety cross talk is assumed to be provided on a system level of the Euroloop functionality: Having “addressed” the expected Euroloop by communicating its assigned SSCode Number (known from the EOLM Packet) to the Loop Receiver, the Kernel expects a Loop message tagged by a Loop Identification Number (NID_LOOP) as assigned to this specimen of Euroloop by the same EOLM Packet (see also sub-clause 5.2.2).

A Loop message consists of a single telegram as defined in [N10].

In the case of the Loop, a loop message is required not to be accepted by the On-board Equipment unless a matching End of Loop Marker (EOLM) Balise as part of a linked chain is encountered first and duly accepted by the On-board Equipment.

### **5.4.6.3.2 Engineering**

### **5.4.6.3.2.1 Assignment of Q_SSCODE**

A Q_SSCODE specified in Table F- 1 of Annex F shall be assigned to each Euroloop Trackside Equipment. This Q_SSCODE specifies the coding of the Euroloop telegrams within the Euroloop Trackside Equipment.

### **5.4.6.3.2.2 Preparation of Euroloop Telegrams**

The preparation of the Euroloop telegram data within the LEU is safety related. Therefore,

the data preparation and

the system deployment

shall comply with SUBSET-091 [N14].

### **5.4.6.3.2.3 Euroloop Engineering Process Requirement**

The safety of the engineering process shall be such that the safety level of the overall system is not compromised.

<!-- end of page 29 -->

## **5.5 Geometrical Reference**

### **5.5.1 Coordinate System**

The three reference axes related to the rails are defined as follows:

- A reference axis in parallel with the rails (the x-axis). The origin of the x-axis shall coincide with the input of the ELC.

- A reference axis at right angles across the rails, and which is level with the top of rails (the y-axis). The origin of the y-axis shall coincide with the middle of the track.

- A reference axis directed upwards, at right angles to the rail plane (the z-axis). Its origin is defined by the height of the top of rail.

Figure 5-3 illustrates the coordinate system used.

<!-- Start of picture text -->
z<br>Origin y Top of Rail<br>LOOMO<br>x<br>Rail Rail Euroloop Leaky<br>Cable (ELC)<br>Termination<br>Half Width w/2<br>Width w<br>Toward Termination of ELC<br><!-- End of picture text -->

**Figure 5-3: Coordinate System**

### **5.5.2 Reference Position**

The term “reference position” is defined as the geometrical location of all points along the Loop section with the coordinates y = 0 mm and z = 300 mm.

<!-- end of page 30 -->
