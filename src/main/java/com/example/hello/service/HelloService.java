package com.example.hello.service;

import org.springframework.stereotype.Service;

@Service
public class HelloService {

    public String getMessage() {
        return "Hello from spring coded by claude";
    }
}
