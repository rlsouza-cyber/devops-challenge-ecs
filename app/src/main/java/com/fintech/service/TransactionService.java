package com.fintech.service;

import com.fintech.exception.InvalidTransactionStateException;
import com.fintech.exception.TransactionNotFoundException;
import com.fintech.model.Transaction;
import com.fintech.model.TransactionRequest;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.util.Collection;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

@Slf4j
@Service
public class TransactionService {

    // Configuração externa via variável de ambiente (injetada pelo ECS via SSM Parameter Store)
    @Value("${app.transaction.max-amount:100000.00}")
    private java.math.BigDecimal maxTransactionAmount;

    @Value("${app.feature.fraud-check-enabled:false}")
    private boolean fraudCheckEnabled;

    private final Map<String, Transaction> store = new ConcurrentHashMap<>();

    public Transaction create(TransactionRequest request) {
        validateAmount(request);

        String id = UUID.randomUUID().toString();
        Transaction tx = Transaction.builder()
                .id(id)
                .description(request.getDescription())
                .amount(request.getAmount())
                .type(request.getType())
                .status(Transaction.TransactionStatus.COMPLETED)
                .referenceId(request.getReferenceId())
                .createdAt(Instant.now())
                .build();

        store.put(id, tx);
        log.info("Transaction created: id={} type={} amount={}", id, tx.getType(), tx.getAmount());
        return tx;
    }

    public Transaction findById(String id) {
        Transaction tx = store.get(id);
        if (tx == null) {
            throw new TransactionNotFoundException(id);
        }
        return tx;
    }

    public Collection<Transaction> findAll() {
        return store.values();
    }

    public Transaction cancel(String id) {
        Transaction tx = findById(id);
        if (tx.getStatus() == Transaction.TransactionStatus.CANCELLED) {
            throw new InvalidTransactionStateException(
                    "Transaction " + id + " is already cancelled");
        }
        if (tx.getStatus() == Transaction.TransactionStatus.FAILED) {
            throw new InvalidTransactionStateException(
                    "Cannot cancel a FAILED transaction: " + id);
        }
        tx.setStatus(Transaction.TransactionStatus.CANCELLED);
        log.info("Transaction cancelled: id={}", id);
        return tx;
    }

    private void validateAmount(TransactionRequest request) {
        if (request.getAmount().compareTo(maxTransactionAmount) > 0) {
            throw new InvalidTransactionStateException(
                    "Amount exceeds the maximum allowed: " + maxTransactionAmount);
        }
    }

    // Para testes - permite inspecionar tamanho do store
    public int count() {
        return store.size();
    }
}
