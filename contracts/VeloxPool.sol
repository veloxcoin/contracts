// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Permit.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {EIP712} from "@openzeppelin/contracts/utils/cryptography/EIP712.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title VeloxPool — troca de VeloxCoin (VLX) por USDC, dentro da VeloxWallet
 *
 * Quem tem VLX vende-a aqui por USDC, ao preco de referencia (R$ 1,00 por
 * VLX, convertido em USDC no momento), com uma comissao fixa de 0,5%.
 *
 * Como funciona:
 *
 *  - Se a pool tem USDC, a troca e na hora, numa so transacao: a VLX vai para
 *    a carteira Operacional da Velox e o USDC para quem vendeu.
 *  - Se nao tem, a troca fica como pedido: a VLX fica guardada AQUI (nao com
 *    a Velox), com o valor em USDC fixado no momento do pedido. Quando a Velox
 *    envia USDC para este contrato, qualquer endereco pode mandar pagar a
 *    fila, do pedido mais antigo para o mais novo.
 *  - Enquanto o pedido nao e pago, quem o fez pode cancela-lo e a VLX volta.
 *
 * O preco vem numa cotacao assinada pelo servidor da Velox (vale minutos) e
 * so e aceite dentro de uma faixa definida pelo dono. Assim, mesmo com o
 * servidor invadido, ninguem troca fora dessa faixa.
 *
 * O que este contrato deliberadamente NAO deixa, e que qualquer pessoa pode
 * conferir no codigo publicado:
 *
 *  - a VLX de um pedido so sai para o proprio dono (cancelando) ou para a
 *    Operacional (com o pedido pago) — nunca para outro lugar;
 *  - o USDC so sai para quem vendeu, para a carteira das comissoes ou, quando
 *    o dono o retira, para a Operacional, e so sem pedidos por pagar;
 *  - a comissao, a Operacional, a carteira das comissoes e o dono sao fixos,
 *    gravados na construcao.
 */
contract VeloxPool is EIP712, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// 0,5% do USDC de cada troca, para a carteira das comissoes.
    uint256 public constant FEE_BPS = 50;
    /// Ninguem troca menos de 10 VLX: abaixo disso a taxa da rede come a troca.
    uint256 public constant MIN_VLX = 10e18;
    /// Uma cotacao assinada nao vale mais do que isto a partir de agora.
    uint256 public constant MAX_QUOTE_LIFETIME = 15 minutes;
    /// Quantos pedidos uma chamada percorre, no maximo (o gas tem limite).
    uint256 public constant MAX_STEPS = 25;

    uint8 public constant PENDING = 1;
    uint8 public constant PAID = 2;
    uint8 public constant CANCELLED = 3;
    /// O USDC recusou o envio a quem vendeu (endereco bloqueado pela Circle):
    /// a VLX volta-lhe, para a fila nao ficar presa.
    uint8 public constant REFUNDED = 4;

    bytes32 private constant QUOTE_TYPEHASH =
        keccak256("Quote(uint256 price,uint64 validUntil)");

    IERC20 public immutable vlx;
    IERC20 public immutable usdc;
    /// Operacional da Velox: recebe a VLX vendida e o USDC retirado.
    address public immutable treasury;
    /// Carteira das comissoes.
    address public immutable feeRecipient;
    /// Quem ajusta a faixa de preco, o cotador e a pausa.
    address public immutable owner;

    /// A chave do servidor que assina as cotacoes.
    address public quoter;
    /// Faixa de preco aceite, em unidades de USDC (6 casas) por 1 VLX.
    uint256 public minPrice;
    uint256 public maxPrice;
    /// Com a pausa, nao entram trocas novas. Cancelar e pagar a fila continuam.
    bool public paused;

    struct Order {
        address seller;
        uint128 vlxAmount;
        uint128 usdcGross; // com a comissao
        uint64 createdAt;
        uint8 status;
    }

    Order[] private _orders;
    /// O primeiro pedido que ainda pode estar por pagar.
    uint256 public nextToPay;
    uint256 public pendingCount;
    /// USDC (com a comissao) que os pedidos por pagar somam.
    uint256 public pendingUsdc;

    event Swapped(address indexed seller, uint256 vlxAmount, uint256 usdcAmount,
        uint256 fee, uint256 price);
    event OrderCreated(uint256 indexed id, address indexed seller, uint256 vlxAmount,
        uint256 usdcAmount, uint256 fee, uint256 price);
    event OrderPaid(uint256 indexed id, address indexed seller, uint256 usdcAmount,
        uint256 fee);
    event OrderCancelled(uint256 indexed id, address indexed seller, uint256 vlxAmount);
    event OrderRefunded(uint256 indexed id, address indexed seller, uint256 vlxAmount);
    event QuoterChanged(address quoter);
    event PriceRangeChanged(uint256 minPrice, uint256 maxPrice);
    event PausedChanged(bool paused);
    event UsdcWithdrawn(uint256 amount);

    error NotOwner();
    error ZeroAddress();
    error IsPaused();
    error BelowMinimum();
    error QuoteExpired();
    error QuoteTooLong();
    error PriceOutOfRange();
    error BadQuote();
    error ZeroUsdc();
    error NoSuchOrder();
    error NotSeller();
    error NotPending();
    error OrdersPending();
    error BadRange();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    constructor(
        IERC20 vlx_,
        IERC20 usdc_,
        address treasury_,
        address feeRecipient_,
        address owner_,
        address quoter_,
        uint256 minPrice_,
        uint256 maxPrice_
    ) EIP712("VeloxPool", "1") {
        if (address(vlx_) == address(0) || address(usdc_) == address(0) ||
            treasury_ == address(0) || feeRecipient_ == address(0) ||
            owner_ == address(0) || quoter_ == address(0)) revert ZeroAddress();
        if (minPrice_ == 0 || minPrice_ > maxPrice_) revert BadRange();
        vlx = vlx_;
        usdc = usdc_;
        treasury = treasury_;
        feeRecipient = feeRecipient_;
        owner = owner_;
        quoter = quoter_;
        minPrice = minPrice_;
        maxPrice = maxPrice_;
    }

    // ------------------------------- Trocar --------------------------------

    /**
     * Vende `vlxAmount` VLX ao preco da cotacao assinada (`price` unidades de
     * USDC por 1 VLX, valida ate `validUntil`). Exige aprovacao previa da VLX
     * para este contrato. Devolve se foi na hora e, se nao, o numero do pedido.
     */
    function swap(uint256 vlxAmount, uint256 price, uint64 validUntil, bytes calldata signature)
        external
        nonReentrant
        returns (bool immediate, uint256 orderId)
    {
        return _swap(vlxAmount, price, validUntil, signature);
    }

    /// O mesmo, com a aprovacao assinada (EIP-2612) na mesma transacao.
    function swapWithPermit(
        uint256 vlxAmount,
        uint256 price,
        uint64 validUntil,
        bytes calldata signature,
        uint256 permitDeadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external nonReentrant returns (bool immediate, uint256 orderId) {
        // Se alguem usou a assinatura antes (copiando-a da fila de transacoes),
        // a aprovacao ja existe e a troca segue igual.
        try IERC20Permit(address(vlx)).permit(
            msg.sender, address(this), vlxAmount, permitDeadline, v, r, s
        ) {} catch {}
        return _swap(vlxAmount, price, validUntil, signature);
    }

    function _swap(uint256 vlxAmount, uint256 price, uint64 validUntil, bytes calldata signature)
        private
        returns (bool immediate, uint256 orderId)
    {
        if (paused) revert IsPaused();
        if (vlxAmount < MIN_VLX) revert BelowMinimum();
        if (block.timestamp > validUntil) revert QuoteExpired();
        if (validUntil > block.timestamp + MAX_QUOTE_LIFETIME) revert QuoteTooLong();
        if (price < minPrice || price > maxPrice) revert PriceOutOfRange();
        bytes32 digest = _hashTypedDataV4(
            keccak256(abi.encode(QUOTE_TYPEHASH, price, validUntil)));
        if (ECDSA.recover(digest, signature) != quoter) revert BadQuote();

        uint256 gross = vlxAmount * price / 1e18;
        if (gross == 0) revert ZeroUsdc();
        uint256 fee = gross * FEE_BPS / 10_000;

        // Quem esta na fila passa a frente: so ha troca na hora sem fila.
        if (pendingCount > 0) _payQueue(MAX_STEPS);

        if (pendingCount == 0 && usdc.balanceOf(address(this)) >= gross) {
            vlx.safeTransferFrom(msg.sender, treasury, vlxAmount);
            usdc.safeTransfer(msg.sender, gross - fee);
            if (fee > 0) usdc.safeTransfer(feeRecipient, fee);
            emit Swapped(msg.sender, vlxAmount, gross - fee, fee, price);
            return (true, 0);
        }

        vlx.safeTransferFrom(msg.sender, address(this), vlxAmount);
        orderId = _orders.length;
        _orders.push(Order({
            seller: msg.sender,
            vlxAmount: uint128(vlxAmount),
            usdcGross: uint128(gross),
            createdAt: uint64(block.timestamp),
            status: PENDING
        }));
        pendingCount += 1;
        pendingUsdc += gross;
        emit OrderCreated(orderId, msg.sender, vlxAmount, gross - fee, fee, price);
        return (false, orderId);
    }

    // ------------------------------ A fila ---------------------------------

    /// Paga os pedidos por ordem de chegada, enquanto houver USDC. Qualquer
    /// endereco pode chamar: so paga a quem pediu.
    function payQueue(uint256 maxSteps) external nonReentrant returns (uint256 paid) {
        return _payQueue(maxSteps > MAX_STEPS ? MAX_STEPS : maxSteps);
    }

    function _payQueue(uint256 maxSteps) private returns (uint256 paid) {
        uint256 i = nextToPay;
        uint256 n = _orders.length;
        uint256 steps;
        while (i < n && steps < maxSteps) {
            Order storage o = _orders[i];
            if (o.status != PENDING) {
                ++i;
                ++steps;
                continue;
            }
            uint256 gross = o.usdcGross;
            // Estritamente por ordem: o seguinte nao passa a frente.
            if (usdc.balanceOf(address(this)) < gross) break;
            uint256 fee = gross * FEE_BPS / 10_000;
            pendingCount -= 1;
            pendingUsdc -= gross;
            if (_tryTransferUsdc(o.seller, gross - fee)) {
                o.status = PAID;
                vlx.safeTransfer(treasury, o.vlxAmount);
                if (fee > 0) usdc.safeTransfer(feeRecipient, fee);
                emit OrderPaid(i, o.seller, gross - fee, fee);
                ++paid;
            } else {
                o.status = REFUNDED;
                vlx.safeTransfer(o.seller, o.vlxAmount);
                emit OrderRefunded(i, o.seller, o.vlxAmount);
            }
            ++i;
            ++steps;
        }
        nextToPay = i;
    }

    /// Cancela um pedido por pagar: a VLX volta a quem o fez.
    function cancel(uint256 id) external nonReentrant {
        if (id >= _orders.length) revert NoSuchOrder();
        Order storage o = _orders[id];
        if (o.seller != msg.sender) revert NotSeller();
        if (o.status != PENDING) revert NotPending();
        o.status = CANCELLED;
        pendingCount -= 1;
        pendingUsdc -= o.usdcGross;
        vlx.safeTransfer(msg.sender, o.vlxAmount);
        emit OrderCancelled(id, msg.sender, o.vlxAmount);
    }

    /// Um envio de USDC que, se o USDC o recusar, devolve falso em vez de
    /// reverter tudo.
    function _tryTransferUsdc(address to, uint256 amount) private returns (bool) {
        (bool ok, bytes memory data) = address(usdc).call(
            abi.encodeCall(IERC20.transfer, (to, amount)));
        return ok && (data.length == 0 || abi.decode(data, (bool)));
    }

    // ------------------------------- O dono --------------------------------

    function setQuoter(address quoter_) external onlyOwner {
        if (quoter_ == address(0)) revert ZeroAddress();
        quoter = quoter_;
        emit QuoterChanged(quoter_);
    }

    function setPriceRange(uint256 minPrice_, uint256 maxPrice_) external onlyOwner {
        if (minPrice_ == 0 || minPrice_ > maxPrice_) revert BadRange();
        minPrice = minPrice_;
        maxPrice = maxPrice_;
        emit PriceRangeChanged(minPrice_, maxPrice_);
    }

    function setPaused(bool paused_) external onlyOwner {
        paused = paused_;
        emit PausedChanged(paused_);
    }

    /// Retira USDC da pool, sempre para a Operacional, e so sem pedidos por
    /// pagar.
    function withdrawUsdc(uint256 amount) external onlyOwner nonReentrant {
        if (pendingCount > 0) revert OrdersPending();
        usdc.safeTransfer(treasury, amount);
        emit UsdcWithdrawn(amount);
    }

    // ----------------------------- Consultas -------------------------------

    function orderCount() external view returns (uint256) {
        return _orders.length;
    }

    /// Detalhe de um pedido: o USDC que quem vendeu recebe e a comissao.
    function orderAt(uint256 id)
        external
        view
        returns (address seller, uint256 vlxAmount, uint256 usdcAmount, uint256 fee,
            uint64 createdAt, uint8 status)
    {
        if (id >= _orders.length) revert NoSuchOrder();
        Order storage o = _orders[id];
        uint256 f = uint256(o.usdcGross) * FEE_BPS / 10_000;
        return (o.seller, o.vlxAmount, o.usdcGross - f, f, o.createdAt, o.status);
    }

    /// O que falta na pool para pagar todos os pedidos (com a comissao).
    function usdcShortfall() external view returns (uint256) {
        uint256 saldo = usdc.balanceOf(address(this));
        return pendingUsdc > saldo ? pendingUsdc - saldo : 0;
    }

    /// Se a fila tem um pedido que o saldo ja paga (para o servidor saber
    /// quando chamar o payQueue).
    function canPayNext() external view returns (bool) {
        uint256 n = _orders.length;
        for (uint256 i = nextToPay; i < n && i < nextToPay + MAX_STEPS; ++i) {
            Order storage o = _orders[i];
            if (o.status == PENDING) return usdc.balanceOf(address(this)) >= o.usdcGross;
        }
        return false;
    }

    /// O resumo que o servidor assina, para quem quiser conferir uma cotacao.
    function quoteDigest(uint256 price, uint64 validUntil) external view returns (bytes32) {
        return _hashTypedDataV4(keccak256(abi.encode(QUOTE_TYPEHASH, price, validUntil)));
    }
}
