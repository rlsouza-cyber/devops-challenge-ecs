package com.fintech.model;

import io.swagger.v3.oas.annotations.media.Schema;
import lombok.Builder;
import lombok.Data;

import java.math.BigDecimal;
import java.time.Instant;

@Data
@Builder
@Schema(description = "Representa uma transação financeira")
public class Transaction {

    @Schema(description = "Identificador único da transação (UUID)", example = "550e8400-e29b-41d4-a716-446655440000")
    private String id;

    @Schema(description = "Descrição da transação", example = "Depósito de salário")
    private String description;

    @Schema(description = "Valor da transação em BRL", example = "5000.00")
    private BigDecimal amount;

    @Schema(description = "Tipo da transação")
    private TransactionType type;

    @Schema(description = "Status atual da transação")
    private TransactionStatus status;

    @Schema(description = "Data/hora de criação (UTC ISO-8601)", example = "2026-07-17T14:00:00Z")
    private Instant createdAt;

    @Schema(description = "ID de referência externo (ex: chave Pix)", example = "pix-uuid-9999", nullable = true)
    private String referenceId;

    public enum TransactionType {
        @Schema(description = "Crédito na conta") CREDIT,
        @Schema(description = "Débito na conta") DEBIT
    }

    public enum TransactionStatus {
        PENDING, COMPLETED, CANCELLED, FAILED
    }
}
