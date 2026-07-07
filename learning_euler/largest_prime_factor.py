"""Project Euler Problem 3: Largest prime factor.

The prime factors of 13195 are 5, 7, 13 and 29.
What is the largest prime factor of the number 600851475143?

Run it:
    python3 learning_euler/largest_prime_factor.py            # uses 600851475143
    python3 learning_euler/largest_prime_factor.py 13195      # any number you pass

goal: iterate over the divisors of the target number backwards and 
return the first one that is prime 

only need to iterate up to root of the target number 
"""

import math

if __name__ == "__main__":
    target_rooted = math.sqrt(600851475143)
    for i in range(int(target_rooted), 1, -1):
        if 600851475143 % i == 0:
            is_prime = True
            # this is just checking if any number up to the root of the number is divisible by any value. 
            #
            for j in range(2, int(math.sqrt(i)) + 1):
                if i % j == 0:
                    is_prime = False
                    break
            if is_prime:
                print(f"Largest prime factor: {i}")
                break
