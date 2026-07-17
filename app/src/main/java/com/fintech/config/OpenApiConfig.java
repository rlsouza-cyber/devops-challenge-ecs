package com.fintech.config;

import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.info.Contact;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.info.License;
import io.swagger.v3.oas.models.servers.Server;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.util.List;

@Configuration
public class OpenApiConfig {

    @Bean
    public OpenAPI transactionApiOpenAPI() {
        return new OpenAPI()
                .info(new Info()
                        .title("Fintech Transaction API")
                        .description("""
                                API para gerenciamento de transações financeiras.
                                
                                **Tipos de transação suportados:** CREDIT e DEBIT
                                
                                **Ciclo de vida de uma transação:**
                                PENDING → COMPLETED → CANCELLED
                                """)
                        .version("1.0.0")
                        .contact(new Contact()
                                .name("Rodrigo Souza")
                                .url("https://github.com/rlsouza-cyber"))
                        .license(new License()
                                .name("MIT")
                                .url("https://opensource.org/licenses/MIT")))
                .servers(List.of(
                        new Server().url("http://localhost:8080").description("Local / Docker Compose"),
                        new Server().url("http://api-hml.fintech.internal").description("Homologação (ECS Fargate)"),
                        new Server().url("https://api.fintech.example.com").description("Produção (ECS Fargate)")
                ));
    }
}
