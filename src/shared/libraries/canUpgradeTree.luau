--!nonstrict

return function(actualLevel, wantedLevel, maxLevel)


    if (actualLevel+ 1) == wantedLevel  and wantedLevel<= maxLevel then 
        return true 
    end
    return false
end