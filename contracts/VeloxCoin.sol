// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";

/// @title VeloxCoin (VLX)
/// @notice Moeda do ecossistema Velox. ERC-20 de supply fixo na Polygon.
/// @dev Decisoes deliberadas, tomadas para dar previsibilidade a quem compra:
///
///  - Supply FIXO. As 1.000.000.000 VLX sao cunhadas uma unica vez, dentro do
///    construtor. Nao existe funcao de cunhagem: nem o criador nem ninguem
///    pode aumentar o supply depois do deploy.
///  - SEM dono e SEM administrador. O contrato nao herda Ownable nem
///    AccessControl. Nao ha como pausar transferencias, congelar carteiras,
///    confiscar saldos ou alterar regras. Nao ha o que renunciar porque
///    nunca houve poder algum.
///  - SEM proxy/upgrade. O codigo publicado e definitivo.
///
///  Queimar (burn) e permitido, mas cada carteira so queima o que e seu.
///  Isso reduz o supply, nunca aumenta, e nao da poder sobre terceiros.
///
///  Permit (EIP-2612) permite aprovar por assinatura, sem gastar gas numa
///  transacao separada. E o padrao usado por exchanges e carteiras modernas.
contract VeloxCoin is ERC20, ERC20Burnable, ERC20Permit {
    /// @notice Supply total e definitivo: 1.000.000.000 VLX (18 casas).
    uint256 public constant TOTAL_SUPPLY = 1_000_000_000 * 10 ** 18;

    /// @param initialHolder Carteira que recebe todo o supply no deploy.
    ///        A distribuicao pelos destinos da tokenomics e feita depois,
    ///        por transferencias normais a partir dessa carteira.
    constructor(address initialHolder)
        ERC20("VeloxCoin", "VLX")
        ERC20Permit("VeloxCoin")
    {
        require(initialHolder != address(0), "VeloxCoin: carteira zero");
        _mint(initialHolder, TOTAL_SUPPLY);
    }
}
