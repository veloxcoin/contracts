# VeloxCoin (VLX) — official smart contracts

Official source code and on-chain addresses of **VeloxCoin (VLX)**, the utility token of the Velox ecosystem, on the **Polygon PoS** network.

- Website: https://veloxgroup.app/veloxcoin/
- Whitepaper: https://veloxgroup.app/veloxcoin/whitepaper/
- Were you offered VeloxCoin? How to check it is official: https://veloxgroup.app/veloxcoin/en/offered/

The token, VeloxLock and the current VeloxPool are verified on Polygonscan: the code published there is the code in this repository.

## Official addresses (Polygon PoS, chain ID 137)

| Contract | Address | What it does |
|---|---|---|
| **VeloxCoin (VLX)** — ERC-20 token | [`0x641f8593AA97a229A0FE2E1020D574fc55635288`](https://polygonscan.com/token/0x641f8593aa97a229a0fe2e1020d574fc55635288#code) | Fixed supply of 1,000,000,000 VLX, minted once. No owner, no admin, no pause, no blacklist, no proxy. |
| **VeloxLock** — time lock | [`0x2852de51663444692f9fe896df8C6404e26ADB25`](https://polygonscan.com/address/0x2852de51663444692f9fe896df8C6404e26ADB25#code) | Holds locked VLX (founder, team and early-use sale buyers) in each beneficiary's name until each release date. No owner. |
| **VeloxPool** — VLX → USDC swap | [`0xCF0e530d49B3832DA144a8E0363087528eFE877E`](https://polygonscan.com/address/0xCF0e530d49B3832DA144a8E0363087528eFE877E#code) | Swap contract used inside VeloxWallet: converts VLX to USDC at a signed quote. Its owner is a hardware wallet. |
| VeloxPool (first version, paused) | [`0xA28E589CC4ab96b7b9bbeA538C515d60B284B202`](https://polygonscan.com/address/0xA28E589CC4ab96b7b9bbeA538C515d60B284B202#code) | Replaced on 21 Nov 2026; paused and empty. Kept for history. |

### Where the 1,000,000,000 VLX are

| Allocation | Share | Wallet |
|---|---|---|
| Early-use sale 1 | 6.8% | `0xE36dB84ba2E265907A56b549228Fc4d2A1Ce7BD6` |
| Stock for sale for use in the apps | 23.2% | `0x8774CDb46159f0E5656E3903dEB6cd2e05018c91` |
| Liquidity | 10% | `0x95a00E62869fdC78Ce0c5Bf6c7633B7A26223a84` |
| User benefits - cashback and rewards | 15% | `0x52c640083903BFB9F1d8cfeB82408Ea9E15C5Cf0` |
| Founder and team (locked in VeloxLock) | 15% | `0x109f7F983090465bdeAd9C5d8104b6049c02Fc0B` |
| Partnerships and marketing | 10% | `0xA189ca04A2aC07049B94e5582Ab191957036109C` |
| Velox Group reserve (cold storage) | 20% | `0x696E8751A8FFfB85049b146D9A3F16F457119194` |

## Not to be confused with

VeloxCoin of Velox Group has **no relation** to other projects that use the name Velox or the ticker VLX: Velox 10 (a 2017–2019 bitcoin investment company), the "Velox (VLX)" token on BNB Chain from 2021 listed on Coinbase and CoinMarketCap, the 2017 Velox coin (veloxcoin.org), or Velas (VLX). VeloxCoin is **not listed on any exchange**: a VLX price page on an exchange or price site belongs to another project.

## Build

Solidity 0.8.24, optimizer on (200 runs), EVM version `paris`, OpenZeppelin Contracts 5.0.2.

---

## Em português

Código-fonte oficial e endereços na rede **Polygon** da **VeloxCoin (VLX)**, o token de utilidade do ecossistema Velox. A moeda, o VeloxLock e a VeloxPool atual estão verificados no Polygonscan.

- Site: https://veloxgroup.app/veloxcoin/
- Me ofereceram VeloxCoin, como confirmar se é oficial: https://veloxgroup.app/veloxcoin/me-ofereceram/

A VLX oficial é só a do contrato `0x641f8593AA97a229A0FE2E1020D574fc55635288`, na Polygon. Ela não está em nenhuma corretora.

Licença: MIT.
