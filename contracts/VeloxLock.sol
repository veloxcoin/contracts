// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title VeloxLock — bloqueio temporal de VeloxCoin (VLX)
 *
 * A VeloxCoin nao tem dono, nem pausa, nem lista negra: uma vez que os tokens
 * estejam numa carteira, ninguem consegue congela-los. Por isso o bloqueio da
 * rodada privada nao pode ser uma promessa — tem de ser este contrato.
 *
 * Como funciona: quem entrega deposita os VLX aqui em nome do comprador, com
 * uma data. A partir dessa data, e so a partir dela, o comprador saca. Ate la
 * os tokens ficam parados neste contrato.
 *
 * O que este contrato deliberadamente NAO tem, e que qualquer pessoa pode
 * conferir no codigo publicado:
 *
 *  - dono, administrador ou papel privilegiado de qualquer tipo;
 *  - forma de cancelar um bloqueio ou de reaver os tokens depositados;
 *  - forma de adiar, encurtar ou alterar uma data ja gravada;
 *  - forma de sacar para outro endereco que nao o do proprio beneficiario.
 *
 * Depositar e permissionless: qualquer endereco pode criar um bloqueio para
 * qualquer beneficiario. Isso e proposital — o beneficiario nunca perde nada
 * por alguem depositar em nome dele, e assim o contrato nao precisa de um
 * administrador para funcionar.
 *
 * O contrato e fixo a um unico token, gravado na construcao. Nao serve para
 * mais nada, o que torna a auditoria curta.
 */
contract VeloxLock {
    using SafeERC20 for IERC20;

    /// Token bloqueado por este contrato. Gravado na construcao, imutavel.
    IERC20 public immutable token;

    struct Lock {
        uint128 amount;
        uint64 unlockAt;
        bool claimed;
    }

    mapping(address => Lock[]) private _locks;

    event Locked(
        address indexed beneficiary,
        uint256 indexed index,
        address indexed depositor,
        uint256 amount,
        uint64 unlockAt
    );
    event Claimed(address indexed beneficiary, uint256 indexed index, uint256 amount);

    error ZeroBeneficiary();
    error ZeroAmount();
    error AmountTooLarge();
    error UnlockNotInFuture();
    error NoSuchLock();
    error AlreadyClaimed();
    error StillLocked(uint64 unlockAt);
    error NothingToClaim();

    constructor(IERC20 token_) {
        if (address(token_) == address(0)) revert ZeroBeneficiary();
        token = token_;
    }

    /**
     * Deposita `amount` em nome de `beneficiary`, sacavel a partir de
     * `unlockAt` (timestamp unix, em segundos). Exige aprovacao previa do
     * token para este contrato.
     *
     * Cada chamada cria um bloqueio novo: o mesmo beneficiario pode ter
     * varios, com datas diferentes, e cada um e sacado por si.
     */
    function lock(address beneficiary, uint256 amount, uint64 unlockAt)
        external
        returns (uint256 index)
    {
        if (beneficiary == address(0)) revert ZeroBeneficiary();
        if (amount == 0) revert ZeroAmount();
        if (amount > type(uint128).max) revert AmountTooLarge();
        if (unlockAt <= block.timestamp) revert UnlockNotInFuture();

        // O token e fixo e conhecido (VLX, sem taxa por transferencia), por
        // isso o valor recebido e exatamente o pedido.
        token.safeTransferFrom(msg.sender, address(this), amount);

        index = _locks[beneficiary].length;
        _locks[beneficiary].push(
            Lock({amount: uint128(amount), unlockAt: unlockAt, claimed: false})
        );
        emit Locked(beneficiary, index, msg.sender, amount, unlockAt);
    }

    /// Saca um bloqueio ja vencido. So o proprio beneficiario consegue.
    function claim(uint256 index) public {
        Lock[] storage list = _locks[msg.sender];
        if (index >= list.length) revert NoSuchLock();

        Lock storage entry = list[index];
        if (entry.claimed) revert AlreadyClaimed();
        if (block.timestamp < entry.unlockAt) revert StillLocked(entry.unlockAt);

        entry.claimed = true; // marca antes de transferir
        uint256 amount = entry.amount;
        token.safeTransfer(msg.sender, amount);
        emit Claimed(msg.sender, index, amount);
    }

    /// Saca de uma vez tudo o que ja venceu.
    function claimAll() external {
        Lock[] storage list = _locks[msg.sender];
        uint256 total;
        uint256 n = list.length;
        for (uint256 i; i < n; ++i) {
            Lock storage entry = list[i];
            if (!entry.claimed && block.timestamp >= entry.unlockAt) {
                entry.claimed = true;
                total += entry.amount;
                emit Claimed(msg.sender, i, entry.amount);
            }
        }
        if (total == 0) revert NothingToClaim();
        token.safeTransfer(msg.sender, total);
    }

    // ----------------------------- Consultas ------------------------------
    // Feitas para serem lidas no Polygonscan por quem quiser conferir.

    /// Quantos bloqueios este beneficiario ja teve (incluindo os sacados).
    function lockCount(address beneficiary) external view returns (uint256) {
        return _locks[beneficiary].length;
    }

    /// Detalhe de um bloqueio.
    function lockAt(address beneficiary, uint256 index)
        external
        view
        returns (uint256 amount, uint64 unlockAt, bool claimed)
    {
        if (index >= _locks[beneficiary].length) revert NoSuchLock();
        Lock storage entry = _locks[beneficiary][index];
        return (entry.amount, entry.unlockAt, entry.claimed);
    }

    /// Total ainda preso, com data por vencer.
    function lockedBalance(address beneficiary) external view returns (uint256 total) {
        Lock[] storage list = _locks[beneficiary];
        uint256 n = list.length;
        for (uint256 i; i < n; ++i) {
            if (!list[i].claimed && block.timestamp < list[i].unlockAt) {
                total += list[i].amount;
            }
        }
    }

    /// Total ja vencido e ainda por sacar.
    function claimableBalance(address beneficiary) external view returns (uint256 total) {
        Lock[] storage list = _locks[beneficiary];
        uint256 n = list.length;
        for (uint256 i; i < n; ++i) {
            if (!list[i].claimed && block.timestamp >= list[i].unlockAt) {
                total += list[i].amount;
            }
        }
    }
}
